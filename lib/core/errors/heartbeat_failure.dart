/// 心跳失败异常（D-16）。
///
/// 由 [ConnectionHealthMonitor] 在 PONG 超时后通过
/// `GrpcConnection.markHeartbeatFailure` 触发，导致 Connection emit
/// `ConnectionStateEvent(fatal)` 走现有 reconnect 路径。
///
/// sealed class 允许类型区分 heartbeat_timeout 与其他网络错误。
/// 不继承 [AppException]（后者是 sealed class，跨库不可继承），
/// 仅作为强类型参数传递，由 [GrpcConnection.markHeartbeatFailure] 消费。
sealed class HeartbeatFailure {
  final String message;
  final int code;
  const HeartbeatFailure({this.message = '', this.code = 0});
}

/// PONG 超时：业务 PING 发出后 8s 内未收到 PONG。
class PongTimeoutHeartbeatFailure extends HeartbeatFailure {
  const PongTimeoutHeartbeatFailure({
    super.message = '心跳超时：PONG 未在 8s 内到达',
    super.code = 1013,
  });
}
