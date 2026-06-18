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
