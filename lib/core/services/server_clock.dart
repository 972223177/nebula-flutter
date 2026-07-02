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
/// ## 漂移
///
/// 客户端时钟频率不一定是 1.0(温度/省电模式),长时间运行后 offset
/// 会漂移。IM 场景下每次重连/重认证都刷新 serverNow,30 分钟内漂移
/// 通常 < 100ms,业务可接受。
///
/// ## 线程安全
///
/// Dart 单线程事件循环,无并发读写问题。
class ServerClock {
  int _offsetMs = 0;
  int _lastSyncAtClientMs = 0;
  int _lastServerNow = 0;
  int _syncCount = 0;

  /// 记录一次"服务端时间样本"。
  ///
  /// [serverNow] 服务端权威时间(LoginResp.serverNow)
  /// [sentAtClientMs] 客户端**发送**请求时本地时间(可选)
  /// [receivedAtClientMs] 客户端**接收**响应时本地时间(可选)
  ///
  /// RTT 校准需要两个时间戳都传;只传 serverNow 时退化为"接收时"做 anchor
  /// (精度差一些,但在弱网或服务端主动 push 场景下仍可接受)。
  void recordServerNow(
    int serverNow, {
    int? sentAtClientMs,
    int? receivedAtClientMs,
  }) {
    final nowClient = DateTime.now().millisecondsSinceEpoch;
    int clientAtServerNow;
    if (sentAtClientMs != null && receivedAtClientMs != null) {
      final rtt = receivedAtClientMs - sentAtClientMs;
      // 防止异常 RTT(时钟回拨/GPS 同步)导致负 offset
      if (rtt >= 0 && rtt < 60 * 1000) {
        clientAtServerNow = receivedAtClientMs + rtt ~/ 2;
      } else {
        clientAtServerNow = receivedAtClientMs;
      }
    } else {
      clientAtServerNow = receivedAtClientMs ?? nowClient;
    }
    _offsetMs = serverNow - clientAtServerNow;
    _lastSyncAtClientMs = nowClient;
    _lastServerNow = serverNow;
    _syncCount++;
  }

  /// 当前校准后的服务端时间(毫秒)。
  ///
  /// 未同步时退化为客户端时间(`offset = 0`)。
  int nowMs() => DateTime.now().millisecondsSinceEpoch + _offsetMs;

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
  int get offsetMs => _offsetMs;

  /// 最近一次同步的服务端时间(测试用)。
  int get lastServerNow => _lastServerNow;

  /// 累计同步次数(测试用)。
  int get syncCount => _syncCount;

  /// 重置(测试用)。
  void reset() {
    _offsetMs = 0;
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
