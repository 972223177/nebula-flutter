/// gRPC 引擎层内部错误码（区别于业务响应码）。
///
/// ## 职责
/// 引擎在 send 失败、pending 排空、心跳超时时返回的错误码，
/// 供上层（GrpcCodec → ErrorMapper）映射为 [ServerException] /
/// [NetworkException] / [UnauthorizedException] 等。
///
/// 与业务响应码的区别：
/// - **业务响应码**：服务端通过 Response.code 返回，语义由后端定义
///   （如 1101 = Token 无效、1200 = 用户不存在）
/// - **引擎内部码**：本类定义，标识 gRPC 引擎自身问题（连接/超时/校验）
///   与业务语义无关，前端不应将其展示给用户
///
/// ## 码位分配
/// - 1005: internalError — 通用兜底（未连接、Isolate 未就绪等）
/// - 1006: invalidRequest — 非法 method 格式
/// - 1007: requestTooLarge — 请求超 5MB 上限
/// - 1008: requestTimeout — 30s 未收到响应
/// - 1009: connectionReset — 强制重连/排空，旧 pending 全部完成此码
/// - 1010: lateResponseExpired — 重连成功后晚到响应窗口过期
/// - 1011: deserializeFailed — 响应 bytes 反序列化失败
class GrpcErrorCode {
  GrpcErrorCode._();

  /// 通用兜底：未连接、Isolate 未就绪、连接已断开。
  static const int internalError = 1005;

  /// method 格式非法（不匹配 `^[a-zA-Z_]+(/[a-zA-Z_]+)+$`）。
  static const int invalidRequest = 1006;

  /// 请求超过 5MB 上限。
  static const int requestTooLarge = 1007;

  /// 请求在 30s 内未收到响应。
  static const int requestTimeout = 1008;

  /// 连接被强制重置（旧 session 失效、登出），pending 全部以此码完成。
  static const int connectionReset = 1009;

  /// 重连成功后晚到响应窗口过期，旧 pending 强制完成。
  static const int lateResponseExpired = 1010;

  /// 响应 bytes 反序列化失败（proto 结构不匹配）。
  static const int deserializeFailed = 1011;

  /// CancelToken 主动取消请求（rebuild 或 dispose）。
  /// 不同于 [requestTimeout]（自然超时）、[connectionReset]（连接断开），
  /// 本码标识调用方主动通过 CancelToken 放弃请求，
  /// completer 仍会被 complete，Future 不会永久挂起，
  /// 上层通过 `token.isCancelled` 守卫跳过结果处理。
  static const int requestCancelled = 1012;

  /// 心跳超时：业务 PING 发出后 8s 内未收到 PONG（D-16）。
  /// 由 [ConnectionHealthMonitor] 检测并通过
  /// `GrpcConnection.markHeartbeatFailure` 触发 fatal 重连路径。
  static const int heartbeatTimeout = 1013;

  /// 缓冲区已满（Phase 24.5 D-03a）。
  /// overflow rejectNew 策略时返回。走 ErrorMapper default 路径
  /// （同 connectionReset），不新增异常类型。
  static const int bufferFull = 1014;
}

/// gRPC 标准 StatusCode（传输层），区别于 [GrpcErrorCode] 引擎层码。
///
/// 两套码体系不同：引擎层码标识 gRPC 引擎自身问题（连接/超时/校验），
/// 本类只用于**请求级错误透传**——传输层失败（UNAVAILABLE 等）时从
/// [GrpcError.code] 取出，随 [GrpcResponse] 回传主 Isolate，供 [ErrorMapper]
/// 区分网络错误 vs 服务端错误。详见 #2（错误码透传）。
class GrpcStatusCode {
  GrpcStatusCode._();

  static const int cancelled = 1;
  static const int unknown = 2;
  static const int deadlineExceeded = 4;
  static const int unimplemented = 12;
  static const int internal = 13;
  static const int unavailable = 14;
}
