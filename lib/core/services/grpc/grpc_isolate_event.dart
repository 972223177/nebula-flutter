/// GrpcIsolate → 主 Isolate 的事件。
sealed class IsolateEvent {
  const IsolateEvent();
}

/// Caller 内部 inbound 事件 sealed 超类。
///
/// 标识由 [ConnectionEventBus.routeRaw] 分流后 add 到 typed controller 的事件子集；
/// [GrpcConnection] 暴露 typed Stream getter，Caller 主动订阅后 add 到自有 inbound controller。
///
/// 不包含 [PongEvent] / [ConnectionStateEvent] — 这些由 Connection 自己的
/// connection-state Stream 体系管理，不进入 Caller inbound controller。
sealed class CallerInboundEvent extends IsolateEvent {
  const CallerInboundEvent();
}

/// GrpcIsolate 解析 RESPONSE envelope 后回传的业务字段。
///
/// 主 Isolate 不接触 Envelope 字节流（CONN-02 边界约束）：GrpcIsolate 内部完成
/// `Envelope.fromBuffer` 拆包，把 `Response.code/msg/result` 提取为结构化字段，
/// GrpcConnection 直接用这些字段构造 `GrpcResponse`。
class ResponseEvent extends CallerInboundEvent {
  final String requestId;

  /// Response.code（业务错误码，200 表示成功）。
  final int code;

  /// Response.msg（人类可读的错误描述，可能为空）。
  final String message;

  /// Response.result（业务载荷的 Protobuf 字节）。空数组表示无 result。
  final List<int> resultBytes;

  const ResponseEvent({
    required this.requestId,
    required this.code,
    required this.message,
    required this.resultBytes,
  });
}

/// GrpcIsolate 解析 PUSH envelope 后回传。
///
/// 直接传 `message.payload` 字节（主 Isolate 不接触完整 Envelope 字节流），
/// 订阅者用 `fromBuffer` 强类型反序列化（这层职责归属 [GrpcCodec.subscribe]）。
class DecodedPushEvent extends CallerInboundEvent {
  /// Message.eventType 值（见 message_type.proto）。
  final int eventType;

  /// Message.payload 字节。订阅者通过 GrpcCodec 拿到 `Stream<T>`。
  final List<int> data;

  const DecodedPushEvent({required this.eventType, required this.data});
}

/// 收到应用层心跳响应
class PongEvent extends IsolateEvent {
  const PongEvent();
}

/// 连接状态类型——GrpcIsolate 对外通知 GrpcConnection 的连接状态。
///
/// 与 GrpcIsolate 内部 `_HandshakeState`（probing/established/failed）的关系：
/// - `_HandshakeState` 是内部决策中心（控制 PING 发送/忽略、心跳启停），不对外暴露。
/// - 本枚举是通知通道：_HandshakeState 每次变更时，按触发路径选择对应值发出事件。
/// - 同一 `failed` 在不同触发路径下对应不同值：_onError → error，_onDone → disconnected。
///
/// [GrpcConnection._handleConnectionState] 是这些事件的消费者，负责决定重连策略。
enum ConnectionStateType { connecting, connected, disconnected, error, fatal }

/// 连接状态变化
///
/// P0-G1 新增 [isGoAway]：true 表示此 error 来自 HTTP/2 GOAWAY frame（服务端
/// 协议层主动断开）。下游 [GrpcConnection._handleConnectionState] 据此决定走
/// `forceReconnect`（立即重连）还是走 `scheduleReconnect`（宽限期后重连）。
class ConnectionStateEvent extends IsolateEvent {
  final ConnectionStateType type;
  final String? message;
  final bool isGoAway;

  /// gRPC 状态码（[GrpcError.code] 的 int 值），用于诊断区分错误类型。
  ///
  /// null 表示非 gRPC 异常（如 SocketException）或未提取（如握手超时、流损坏、
  /// 纯 [_onDone] 断连）。仅 [ConnectionStateType.error] 事件携带码（由 [_onError]
  /// 直接提取）；[ConnectionStateType.disconnected] 事件本身不带码——真实断网若先
  /// 经 [_onError]，Caller 已在 error 事件中用该码 drain 过一次，disconnected 再 drain
  /// 时 `_pending` 已空，带码与否无差别；若纯 [_onDone]（服务端 COMPLETE / 静默断网）
  /// 则本就无码可带。下游 [ConnectionHealthMonitor] 将 error 事件的码附加到健康记录
  /// 的 message 用于诊断，但 **不替换** [GrpcErrorCode.internalError]（`GrpcErrorCode`
  /// 内部错误码与 gRPC StatusCode 是不同体系）。
  final int? grpcStatusCode;
  const ConnectionStateEvent({
    required this.type,
    this.message,
    this.isGoAway = false,
    this.grpcStatusCode,
  });
}

/// 错误
class ErrorEvent extends CallerInboundEvent {
  final String message;
  final String? requestId;
  final String? stackTrace;

  /// gRPC 传输层状态码（[GrpcError.code] 的 int 值）。
  ///
  /// 仅当该 per-request 错误源自 gRPC 传输错误时非空；本地检查
  /// （"连接未就绪"等）为 null。[GrpcCaller] 透传到 [PendingPool.completeError]。
  final int? grpcStatusCode;
  const ErrorEvent(
    this.message, {
    this.requestId,
    this.stackTrace,
    this.grpcStatusCode,
  });
}

/// 重连成功事件（CONN-06 断连补偿 5 步触发点）。
///
/// 当且仅当 GrpcConnection 此前已建立过连接、且本次 `connected` 属于"断连恢复"
/// （非首次连接、非 hard-reset）时才会发出：
/// - 断网恢复 / 服务端 GOAWAY / 前台恢复 / 手动重试后的重连 → 发出
/// - 首次连接（冷启动）→ 不发出
/// - 硬重置（switchHost / 登出吊销，[GrpcConnection.forceReconnect(reason: ReconnectReason.hardReset)]）
///   → 不发出，避免误触发补偿流程 / 跨 host 串数据
///
/// 不携带 userId —— GrpcConnection 是纯传输层，不感知业务身份。
/// 需要 userId 的消费者（如 [ReconnectCompensationService]）自行从 [TokenManager] 获取。
class ReconnectSuccessEvent extends IsolateEvent {
  /// 重连成功的本地时间戳。
  final DateTime reconnectedAt;

  const ReconnectSuccessEvent({required this.reconnectedAt});
}