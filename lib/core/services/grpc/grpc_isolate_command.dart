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

/// 发送 bytes 到 gRPC 流
class SendBytesCommand extends IsolateCommand {
  final List<int> data;
  const SendBytesCommand({super.requestId, required this.data});
}

/// 断开连接
class DisconnectCommand extends IsolateCommand {
  const DisconnectCommand();
}
