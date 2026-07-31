/// 主 Isolate → GrpcIsolate 的命令。
sealed class IsolateCommand {
  final String? requestId;
  const IsolateCommand({this.requestId});
}

/// 连接级 metadata 工厂。
///
/// 建连（首连 / 重连）时由该回调**同步**生成 [ConnectCommand.metadata]。
/// 返回类型用函数 `Map<String, String> Function()` 而非 plain `Map<String,
/// String>` 值，是为了让**首连与重连共用同一生成入口**、且能在重连时拿到
/// 生成逻辑的最新闭包（而不是从 [ConnectionSnapshot] 搬运一个可能过期的
/// map 副本，后者会污染其"连接控制面句柄"语义）。
///
/// **性能约束（重要）**：本工厂在**每次建连都会被调用**（首连一次 + 每次
/// 重连一次），因此**禁止在工厂体内做任何重计算或异步读**（如读存储、
/// 解密、联网）。连接级 metadata 在本项目只会是**静态值**（设备唯一 key、
/// 客户端版本、region hint 等启动期即确定的量）。正确写法是：在更早的
/// 启动阶段把这类值算好 / 异步读好，再由工厂**闭包捕获**返回——
///
/// ```dart
/// final deviceKey = await secureStorage.read('device_key'); // 启动期一次
/// metadataFactory: () => {'device_key': deviceKey!},         // 闭包捕获，零重算
/// ```
///
/// 签名为**同步**且刻意不做成 `Future`：gRPC 官方语义中 metadata 的生命周期
/// 是一次 RPC，**没有"连接级 async metadata"这一等概念**；连接级只需
/// TLS/Transport Credentials 与每请求经 `Envelope.Request.metadata` 携带的
/// token（per-request 鉴权，本项目已采用）。保留函数形态（而非退化为 plain
/// map）仅为首连/重连调用形态统一，并为未来极个别"每次建连需新鲜值"的场景
/// 留最小灵活性；当前及可见未来无此需求，工厂**必须**返回闭包捕获的静态值。
///
/// 默认实现见 [defaultConnectMetadataFactory]：返回空 map，符合服务端
/// per-request 鉴权粒度（建连 metadata 不校验 token）。若未来需加连接级
/// 固定 metadata（如设备唯一 key），提供自定义 [ConnectMetadataFactory]
/// 即可，首连与重连共用同一工厂，无需改动调用点。
typedef ConnectMetadataFactory = Map<String, String> Function();

/// 默认连接级 metadata 工厂：空 map。
///
/// 当前服务端声明建连（ConnectCommand）不携带、也不校验任何连接级凭据
/// （鉴权粒度是 per-request，token 仅由业务请求经 Envelope.Request.metadata 携带）。
const ConnectMetadataFactory defaultConnectMetadataFactory = _emptyConnectMetadata;

Map<String, String> _emptyConnectMetadata() => const <String, String>{};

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
