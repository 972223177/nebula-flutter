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

/// 应用层心跳 PING（Phase 26）。
///
/// 与 [SendRequestCommand]（走 `system/ping` 完整 Dispatcher 链路）的区别：
/// - **目的**：维持 Presence TTL + 检测双向流活性（连接层心跳）。
/// - **路径**：GrpcIsolate 直接组装 `Envelope(direction: Direction.PING,
///   request_id)` 并写入双向流，**不**经业务 Dispatcher / AuthInterceptor。
/// - **TTL**：服务端收到 PING 后会续期在线状态（参见 `envelope.proto` Direction 注释），
///   因此是客户端**保活**的正确路径；而 `system/ping` **不会**续 TTL，server 端
///   Presence 会被静默过期 —— 是个坑。
///
/// 系统 `system/ping`（Request/Response 路径）仅留给"建流后未登录的预检"或
/// "服务端诊断"这两个窄场景（参考 Phase 26 D-XX 决策）。
///
/// 不读响应载荷——PONG 由 `_onPong` 通过 `Envelope.direction == PONG` 单独路由。
class SendPingCommand extends IsolateCommand {
  /// 可选关联 ID（用于服务端日志 / 链路追踪）。不传则由 GrpcIsolate 自动生成。
  const SendPingCommand({super.requestId});
}
