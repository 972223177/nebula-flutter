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
///   - 同时按 RTT 倒数加权:RTT 越小的样本越接近真实网络延迟,权重越高
///   - RTT 超过最小 RTT 2 倍的样本会被大幅降权,避免抖动样本拉偏结果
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

/// 滑动窗口最大样本数。
const int kMaxSamples = 8;

/// 离线阈值:距离上次同步超过此值视为"陈旧样本不可信",下次同步清空队列。
const int kOfflineThresholdMs = 10 * 60 * 1000; // 10 分钟

/// 单次 RTT 上限:超过此值视为异常(时钟回拨/GPS 同步),退化为无 RTT 校准。
const int kMaxRttMs = 60 * 1000; // 60 秒

/// 合法 offset 绝对值上限:超过此值视为异常(本地时间错乱),样本被丢弃。
const int kMaxOffsetAbsMs = 24 * 60 * 60 * 1000; // ±24 小时

/// 单个 offset 样本,附带本次同步的 RTT(可选)。
///
/// [rtt] 仅在调用方同时提供 [sentAtClientMs] 和 [receivedAtClientMs]
/// 且 RTT 落在合法区间时才有值。RTT 越小,样本受网络抖动影响越小,
/// 在加权平均中应获得更高权重。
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

  /// 当前 offset(派生属性):样本队列指数加权 + RTT 倒数加权平均。
  ///
  /// 空队列时为 0(未同步,nowMs() 退化为客户端时间)。
  int get _weightedOffsetMs {
    if (_samples.isEmpty) return 0;
    // toList 一次避免 Queue.elementAt 的 O(n²) 累积
    final samples = _samples.toList();

    // 计算最小 RTT,作为后续 RTT 加权的基准
    int? minRtt;
    for (final sample in samples) {
      final rtt = sample.rtt;
      if (rtt != null && rtt > 0 && (minRtt == null || rtt < minRtt)) {
        minRtt = rtt;
      }
    }

    double weightedSum = 0;
    double weightSum = 0;
    double timeWeight = 0.5; // 最新样本时间权重
    for (int i = samples.length - 1; i >= 0; i--) {
      final sample = samples[i];
      double rttWeight = 1.0;
      final rtt = sample.rtt;
      if (minRtt != null && rtt != null && rtt > 0) {
        // RTT 越小越可信;RTT 超过最小 2 倍时大幅降权
        rttWeight = minRtt / rtt;
        if (rtt > minRtt * 2) {
          rttWeight *= 0.25;
        }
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
    }

    // 加入滑动窗口
    _samples.add(_Sample(offset: rawOffset, rtt: rtt));
    if (_samples.length > kMaxSamples) {
      _samples.removeFirst();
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
  /// 滑动窗口指数加权 + RTT 倒数加权平均;空队列时为 0(未同步)。
  int get offsetMs => _weightedOffsetMs;

  /// 最近一次同步的服务端时间(测试用)。
  int get lastServerNow => _lastServerNow;

  /// 累计同步次数(测试用,含丢弃的异常样本)。
  int get syncCount => _syncCount;

  /// 滑动窗口当前样本数(测试/调试用)。
  int get sampleCount => _samples.length;

  /// 当前样本中的最小 RTT(无 RTT 样本时返回 null)。
  ///
  /// 最小 RTT 是判断当前 offset 质量的重要指标:RTT 越小,offset 越可信。
  int? get minRttMs {
    int? minRtt;
    for (final sample in _samples) {
      final rtt = sample.rtt;
      if (rtt != null && rtt > 0 && (minRtt == null || rtt < minRtt)) {
        minRtt = rtt;
      }
    }
    return minRtt;
  }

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