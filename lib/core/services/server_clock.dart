/// 基于服务端时间的客户端时钟。
///
/// 背景:客户端 `DateTime.now()` 不可信(用户改本机时钟)。但 IM 业务的
/// 时间字段(消息排序、未读/超时、token 过期等)需要稳定时间基准。
///
/// 方案:利用 [LoginResp.serverNow](nebula/user/user.pb.dart) 服务端权威
/// 时间锚点,估算 `client → server` 的 offset,后续 `nowMs()` 输出校准时间。
///
/// ## RTT 校准算法
///
/// 单次 RPC 的真实延迟是 RTT/2(假设客户端→服务端、服务端→客户端延迟对称):
/// ```
/// T0 = 客户端发送请求时本地时间
/// T1 = 客户端接收响应时本地时间
/// N0 = 响应中 serverNow(服务端发出响应时的服务端时间)
/// rtt = T1 - T0
/// estimatedServerNowAtT1 = N0 + rtt/2  // 服务端响应在路上又飞了 rtt/2
/// offset = estimatedServerNowAtT1 - T1  // T1 时刻客户端应比服务端慢多少
/// ```
///
/// 后续校准时间:
/// ```
/// serverNow(t) = clientNow(t) + offset
/// ```
///
/// ## 采样滑动平均(B 任务核心)
///
/// 单次同步的 offset 受 RTT 抖动/时钟回拨影响,直接用最新值会有毛刺。
/// 维护最近 [kMaxSamples] 个 offset 样本,每个样本记录本次 RTT:
///   - 最新样本时间权重 0.5,前 1 样本 0.25,前 2 样本 0.125,以此类推
///   - 同时按 RTT 加权:(minRtt / rtt)^n 连续平滑衰减,低 RTT 样本更可信
///   - 指数 n 可配置(默认 2),无断崖式惩罚,避免抖动样本拉偏结果
///   - 无 RTT 的样本退化为纯时间指数加权
///   - 抗单次异常值(异常 RTT/负 offset/超大 offset 直接丢弃,不入队列)
///
/// 样本满后 FIFO 淘汰最旧样本。
///
/// ## 离线时长检测
///
/// 长时离线(> [kOfflineThresholdMs],默认 10min)后:
///   - 客户端时钟可能已大幅漂移(GPS 同步/省电模式切换)
///   - 即使样本队列非空,旧样本也不可靠
///   - 下次同步时**清空样本队列**,本次作为新"首次同步"对待
///
/// 调用方无需关心,`recordServerNow` 自治处理。
///
/// ## 漂移
///
/// 客户端时钟频率不一定是 1.0(温度/省电模式),长时间运行后 offset
/// 会漂移。IM 场景下每次重连/重认证都刷新 serverNow(滑动平均自带纠偏),
/// 30 分钟内漂移通常 < 100ms,业务可接受。
///
/// ## 线程安全
///
/// Dart 单线程事件循环,无并发读写问题。
library;

import 'dart:collection';
import 'dart:math';

/// 滑动窗口最大样本数。
const int kMaxSamples = 8;

/// 离线阈值:距离上次同步超过此值视为"陈旧样本不可信",下次同步清空队列。
const int kOfflineThresholdMs = 10 * 60 * 1000; // 10 分钟

/// 单次 RTT 上限:超过此值视为异常(时钟回拨/GPS 同步),退化为无 RTT 校准。
const int kMaxRttMs = 60 * 1000; // 60 秒

/// 合法 offset 绝对值上限:超过此值视为异常(本地时间错乱),样本被丢弃。
const int kMaxOffsetAbsMs = 24 * 60 * 60 * 1000; // ±24 小时

/// RTT 加权指数:使用 (minRtt / rtt)^n 连续平滑衰减。
///
/// 指数越大,高 RTT 样本衰减越快。2 表示二次方衰减,
/// 无断崖式惩罚(与硬阈值不同),200ms→201ms 权重连续变化。
const int _kRttWeightExponent = 2;

/// 单个 offset 样本,附带本次同步的 RTT(可选)。
///
/// 为什么需要 RTT?
/// 单次计算的 offset = serverNow - (receivedAt + rtt/2),
/// 其中 rtt/2 是"服务端响应在路上飞的时间"的估计值。
/// 这个估计在理想对称网络下准确,但在抖动网络下误差大。
/// 因此样本旁携带 RTT,让加权平均算法可以"更信任低 RTT 样本":
/// RTT 越小 → 网络越稳定 → offset 估算越准 → 权重越高。
///
/// [rtt] 仅在调用方同时提供 [sentAtClientMs] 和 [receivedAtClientMs]
/// 且 RTT 落在合法区间 [0, kMaxRttMs) 时才有值。否则为 null,
/// 该样本在加权时退化到纯时间加权(权重不受 RTT 影响)。
class _Sample {
  final int offset;
  final int? rtt;

  const _Sample({required this.offset, this.rtt});
}

class ServerClock {
  /// 滑动窗口样本(最新样本在队尾)。
  final Queue<_Sample> _samples = Queue<_Sample>();

  /// 距离上次同步的客户端时间(用于离线检测)。
  int _lastSyncAtClientMs = 0;

  /// 最近一次同步的服务端时间(测试/调试用)。
  int _lastServerNow = 0;

  /// 累计同步次数(含丢弃的异常样本)。
  int _syncCount = 0;

  /// 当前样本中的最小 RTT(由 [recordServerNow] 在增删样本时维护)。
  ///
  /// 设计意图:[_weightedOffsetMs] 每次被 [nowMs()] 调用时都会触发,
  /// 若每次遍历队列找 minRtt 会产生不必要的 O(n) 开销(n≤8,但调用频率高)。
  /// 缓存到 [recordServerNow] 一次更新、多次读取,复杂度从 O(n) 降为 O(1)。
  ///
  /// 失效场景:
  /// - [reset()] 清空队列时置 null
  /// - 离线检测触发 `_samples.clear()` 时置 null
  /// - FIFO 淘汰到恰好是 minRtt 的样本时,重新扫描剩余样本
  int? _cachedMinRtt;

  /// 当前 offset(派生属性):样本队列指数加权 + RTT 连续二次方加权平均。
  ///
  /// 空队列时为 0(未同步,nowMs() 退化为客户端时间)。
  ///
  /// ---
  /// ## 加权算法详解
  ///
  /// 每个样本的最终权重 = timeWeight × rttWeight,两项乘积:
  ///
  /// ### 1. 时间指数衰减 (timeWeight)
  ///
  /// 滑动窗口内样本按时间远近分配递减权重:越新的样本对 offset 影响越大。
  /// 遍历方向:从队尾(最新)到队头(最旧),权重每步折半。
  ///
  /// ```
  /// 位置:   队尾(最新) → 前1 → 前2 → 前3 → ... → 队头(最旧)
  /// 权重:   0.5         0.25   0.125  0.0625 ...
  /// 含义:   最新样本贡献 50%,越旧衰减越快
  /// ```
  ///
  /// ### 2. RTT 倒数加权 (rttWeight)
  ///
  /// 理论基础:RTT 越小的样本,网络路径越稳定,rtt/2 对称假设越可靠,
  /// 因此 offset 估算越精准,应给更高权重。
  ///
  /// ```
  /// rttWeight = (minRtt / rtt)^n      // n 默认 2
  /// ```
  ///
  /// - RTT == minRtt → rttWeight = 1.0 (满分,全信)
  /// - RTT == 2×minRtt → rttWeight = (1/2)^2 = 0.25 (仅 25% 信任度)
  /// - RTT == 5×minRtt → rttWeight = (1/5)^2 = 0.04 (几乎忽略)
  /// - 样本无 RTT → rttWeight = 1.0 (退化为纯时间加权)
  ///
  /// 为什么用二次方而不是硬阈值?
  /// 旧方案:"RTT > 2×minRtt 时 ×0.25"存在断崖——200ms 权重 0.5,
  /// 201ms 权重 0.125。连续衰减消除了这种不稳定跳变,
  /// 使 200→201ms 的 1ms 差异不会引起权重骤降 4 倍。
  ///
  /// ### 3. 最终加权平均
  ///
  /// ```
  /// weightedOffset = SUM(sample.offset × timeWeight × rttWeight)
  ///                ----------------------------------------------
  ///                 SUM(timeWeight × rttWeight)
  /// ```
  ///
  /// ### 4. 具体数值示例
  ///
  /// 假设窗口内有 2 个样本(最新在前):
  ///
  /// | 样本 | offset | RTT | timeWeight | rttWeight | 最终权重 |
  /// |------|--------|-----|------------|-----------|----------|
  /// | 样本2(新) | 50 | 100ms(minRtt) | 0.5 | (100/100)²=1.0 | 0.50 |
  /// | 样本1(旧) | 550 | 500ms | 0.25 | (100/500)²=0.04 | 0.01 |
  ///
  /// ```
  /// 分子 = 50×0.50 + 550×0.01 = 25 + 5.5 = 30.5
  /// 分母 = 0.50 + 0.01 = 0.51
  /// offset = 30.5 / 0.51 ≈ 59.8 → 60 ms
  /// ```
  ///
  /// 低 RTT 样本(100ms)被信任,高 RTT 样本(500ms)几乎被忽略。
  ///
  /// ### 5. minRtt 缓存机制
  ///
  /// [_cachedMinRtt] 由 [recordServerNow] 在增删样本时维护:
  /// - 新增样本:O(1) 比较,更新为更小值
  /// - FIFO 淘汰最旧:若淘汰的恰好是缓存值,则重新扫描(≤8 个)
  /// - 离线下线清空:同时置 null
  ///
  /// 收益: [nowMs()] 每调用一次都会触发 getter,避免每次 O(n) 遍历。
  int get _weightedOffsetMs {
    if (_samples.isEmpty) return 0;
    return _computeWeightedAverage(_samples.toList(), _cachedMinRtt);
  }

  /// 指数时间衰减 + RTT 倒数加权的滑动平均计算。
  ///
  /// 越新的样本时间权重越高（从 0.5 起步每步折半），
  /// 低 RTT 样本通过 `(minRtt/rtt)^n` 获得更高信任度。
  /// [samples] 按时间升序排列（队头最旧，队尾最新）。
  static int _computeWeightedAverage(List<_Sample> samples, int? cachedMinRtt) {
    double weightedSum = 0;
    double weightSum = 0;
    double timeWeight = 0.5; // 最新样本时间权重
    for (int i = samples.length - 1; i >= 0; i--) {
      final sample = samples[i];
      double rttWeight = 1.0;
      final rtt = sample.rtt;
      if (cachedMinRtt != null && rtt != null && rtt > 0) {
        // 连续平滑衰减:(minRtt / rtt)^n,无断崖式惩罚
        rttWeight = pow(cachedMinRtt / rtt, _kRttWeightExponent).toDouble();
      }
      final weight = timeWeight * rttWeight;
      weightedSum += sample.offset * weight;
      weightSum += weight;
      timeWeight *= 0.5;
    }
    return (weightedSum / weightSum).round();
  }

  /// 记录一次"服务端时间样本"。
  ///
  /// [serverNow] 服务端权威时间(LoginResp.serverNow)
  /// [sentAtClientMs] 客户端**发送**请求时本地时间(可选)
  /// [receivedAtClientMs] 客户端**接收**响应时本地时间(可选)
  ///
  /// RTT 校准需要两个时间戳都传;只传 serverNow 时退化为"接收时"做 anchor
  /// (精度差一些,但在弱网或服务端主动 push 场景下仍可接受)。
  ///
  /// 异常样本(RTT 超限 / offset 超限)会被丢弃,不入滑动窗口。
  /// 离线后(> 10min)再同步会自动清空旧样本。
  void recordServerNow(
    int serverNow, {
    int? sentAtClientMs,
    int? receivedAtClientMs,
  }) {
    _syncCount++;
    final nowClient = DateTime.now().millisecondsSinceEpoch;
    int clientAtServerNow;
    int? rtt;
    if (sentAtClientMs != null && receivedAtClientMs != null) {
      rtt = receivedAtClientMs - sentAtClientMs;
      // 防止异常 RTT(时钟回拨/GPS 同步)导致负 offset
      if (rtt >= 0 && rtt < kMaxRttMs) {
        clientAtServerNow = receivedAtClientMs + rtt ~/ 2;
      } else {
        clientAtServerNow = receivedAtClientMs;
        rtt = null; // 异常 RTT 不记录,避免污染 RTT 加权
      }
    } else {
      clientAtServerNow = receivedAtClientMs ?? nowClient;
    }
    final rawOffset = serverNow - clientAtServerNow;

    // 异常 offset 丢弃(本地时钟错乱/极端 RTT 抖动)——但仍更新时间戳,
    // 避免持续触发"离线重置"导致样本永远建不起来
    if (rawOffset.abs() > kMaxOffsetAbsMs) {
      _lastSyncAtClientMs = nowClient;
      _lastServerNow = serverNow;
      return;
    }

    // 离线后(距离上次同步 > 10min)——清空旧样本,本次作为新"首次同步"对待。
    // 原因:长时离线期间客户端时钟可能已大幅漂移(GPS/省电模式切换),
    // 旧样本不靠谱,留之无益。
    if (_lastSyncAtClientMs > 0 &&
        nowClient - _lastSyncAtClientMs > kOfflineThresholdMs) {
      _samples.clear();
      _cachedMinRtt = null;
    }

    // 加入滑动窗口
    _samples.add(_Sample(offset: rawOffset, rtt: rtt));

    // 维护 minRtt 缓存:新样本的 RTT 若更小则更新
    if (rtt != null && rtt > 0) {
      _cachedMinRtt = _cachedMinRtt == null
          ? rtt
          : (_cachedMinRtt! < rtt ? _cachedMinRtt : rtt);
    }

    // FIFO 淘汰最旧样本
    if (_samples.length > kMaxSamples) {
      final removed = _samples.removeFirst();
      final removedRtt = removed.rtt;
      // 若淘汰的恰好是缓存的最小 RTT 样本,则重新扫描
      if (removedRtt != null &&
          removedRtt > 0 &&
          removedRtt == _cachedMinRtt) {
        _cachedMinRtt = null;
        for (final sample in _samples) {
          final r = sample.rtt;
          if (r != null &&
              r > 0 &&
              (_cachedMinRtt == null || r < _cachedMinRtt!)) {
            _cachedMinRtt = r;
          }
        }
      }
    }

    _lastSyncAtClientMs = nowClient;
    _lastServerNow = serverNow;
  }

  /// 当前校准后的服务端时间(毫秒)。
  ///
  /// 未同步时退化为客户端时间(`offset = 0`)。
  int nowMs() =>
      DateTime.now().millisecondsSinceEpoch + _weightedOffsetMs;

  /// 当前校准后的服务端时间,返回 [DateTime] 对象。
  ///
  /// 给需要 DateTime 类型(而非 int 毫秒)的场景用,如
  /// `pendingPool._sentAt[id] = serverClock.now()` 这种结构无需改类型。
  /// 未同步时退化为 `DateTime.now()`。
  DateTime now() {
    if (!isSynced) return DateTime.now();
    return DateTime.fromMillisecondsSinceEpoch(nowMs());
  }

  /// 是否已完成至少一次同步。
  bool get isSynced => _lastSyncAtClientMs > 0;

  /// 距离上次同步的客户端耗时(用于监控漂移/告警)。
  int get msSinceLastSync =>
      DateTime.now().millisecondsSinceEpoch - _lastSyncAtClientMs;

  /// 当前 offset(用于调试日志,正数表示客户端比服务端快)。
  ///
  /// 指数时间加权 + RTT 连续二次方加权平均;空队列时为 0(未同步)。
  int get offsetMs => _weightedOffsetMs;

  /// 最近一次同步的服务端时间(测试用)。
  int get lastServerNow => _lastServerNow;

  /// 累计同步次数(测试用,含丢弃的异常样本)。
  int get syncCount => _syncCount;

  /// 滑动窗口当前样本数(测试/调试用)。
  int get sampleCount => _samples.length;

  /// 当前样本中的最小 RTT(无 RTT 样本时返回 null)。
  ///
  /// 由 [recordServerNow] 维护缓存,O(1) 读取,无需遍历。
  int? get minRttMs => _cachedMinRtt;

  /// 当前样本的平均 RTT(无 RTT 样本时返回 null)。
  int? get avgRttMs {
    int sum = 0;
    int count = 0;
    for (final sample in _samples) {
      final rtt = sample.rtt;
      if (rtt != null && rtt > 0) {
        sum += rtt;
        count++;
      }
    }
    return count > 0 ? sum ~/ count : null;
  }

  /// 重置(测试用)。
  void reset() {
    _samples.clear();
    _cachedMinRtt = null;
    _lastSyncAtClientMs = 0;
    _lastServerNow = 0;
    _syncCount = 0;
  }
}

/// 全局 ServerClock 单例。
///
/// 业务代码读 `serverClock.nowMs()` 替代 `DateTime.now().millisecondsSinceEpoch`。
/// 不通过 Riverpod 暴露,因为它是无状态轻量单例(无依赖),且需要
/// 在 [AuthRepository] 等**不依赖** Riverpod 的地方访问。
final ServerClock serverClock = ServerClock();