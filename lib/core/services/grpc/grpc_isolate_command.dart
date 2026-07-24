/// 主 Isolate → GrpcIsolate 的命令。
sealed class IsolateCommand {
  final String? requestId;
  const IsolateCommand({this.requestId});
}

/// 连接到 gRPC 服务器
class ConnectCommand extends IsolateCommand {
  final String host;
  final int port;
  final Map<String, String> metadata;
  const ConnectCommand({
    super.requestId,
    required this.host,
    this.port = 9090,
    this.metadata = const {},
  });
}

/// 业务请求描述：GrpcIsolate 内部从 method/paramsBytes/metadata 重建 Envelope。
///
/// CONN-02 重构：主 Isolate 不再 import Envelope，也不再自己拼包。
/// GrpcIsolate 拿到该命令后组装 `Envelope(direction: REQUEST, requestId,
/// request: Request(method, params, metadata))` 并写入双向流。
class SendRequestCommand extends IsolateCommand {
  /// gRPC 方法路径（如 `user/login`、`chat/send`）。
  final String method;

  /// Protobuf 序列化后的请求载荷。
  final List<int> paramsBytes;

  /// 请求 metadata（authorization 等）。
  final Map<String, String> metadata;

  const SendRequestCommand({
    required super.requestId,
    required this.method,
    required this.paramsBytes,
    this.metadata = const {},
  });
}

/// 断开连接
class DisconnectCommand extends IsolateCommand {
  const DisconnectCommand();
}

/// 业务心跳探活（Phase 26 D-XX 协议切换）。
///
/// 与 [SendRequestCommand]（走 `system/ping` 完整 Dispatcher 链路）的关键区别：
/// - **不走 Dispatcher**：本命令直接写 `Envelope(direction: Direction.PING, requestId)`，
///   不经业务拦截器 / AuthInterceptor / response 处理；
/// - **服务端语义**：服务端 [Direction.PING] 会**续保 Presence online TTL**，
///   保证客户端"在线"状态不静默过期——`system/ping`（Request/Dispatcher）**不会**续 TTL；
/// - **响应路径**：服务端 PONG 走 [onPongEvent] 流（不是 Dispatcher 响应），
///   因此 [HeartbeatService] 直接订阅 `connection.onPongEvent` 即可。
///
/// `system/ping` 保留用于"建流后未登录的预检"或"服务端诊断"等窄场景。
class SendPingCommand extends IsolateCommand {
  const SendPingCommand({super.requestId});
}
