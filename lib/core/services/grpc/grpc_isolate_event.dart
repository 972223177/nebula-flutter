/// GrpcIsolate → 主 Isolate 的事件。
sealed class IsolateEvent {
  const IsolateEvent();
}

/// 收到响应 bytes
class ResponseBytesEvent extends IsolateEvent {
  final String requestId;
  final List<int> data;
  const ResponseBytesEvent({required this.requestId, required this.data});
}

/// 收到推送 bytes
class PushBytesEvent extends IsolateEvent {
  final int eventType;
  final List<int> data;
  const PushBytesEvent({required this.eventType, required this.data});
}

/// 收到应用层心跳响应
class PongEvent extends IsolateEvent {
  const PongEvent();
}

/// 连接状态变化
class ConnectionStateEvent extends IsolateEvent {
  final String type;
  final String? message;
  const ConnectionStateEvent({required this.type, this.message});
}

/// 错误
class ErrorEvent extends IsolateEvent {
  final String message;
  final String? requestId;
  const ErrorEvent(this.message, {this.requestId});
}

/// 重连成功事件（CONN-06 断连补偿 5 步触发点）。
///
/// 仅当 GrpcEngine 从"重连中"状态（`_retryCount > 0`）恢复到 connected
/// 时才会发出；首次连接不会发出，避免误触发补偿流程。
class ReconnectSuccessEvent extends IsolateEvent {
  /// 当前登录用户 ID（用于补偿流程中定位会话/缓存归属）。
  /// 暂以 'unknown' 占位，待 TokenManager 暴露 getCurrentUserId() 后接入。
  final String userId;

  /// 重连成功的本地时间戳。
  final DateTime reconnectedAt;

  const ReconnectSuccessEvent({required this.userId, required this.reconnectedAt});
}
