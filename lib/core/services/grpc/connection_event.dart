import 'package:nebula_flutter/core/services/grpc/grpc_error_code.dart';

/// 连接事件的细粒度 sealed class 层级（Phase 22 决策 D-05）。
///
/// ## 设计
///
/// `ConnectionEvent` 是 `ConnectionHealthMonitor` 对外暴露的 `Stream<ConnectionEvent>` 载荷类型，
/// 与现有 `ConnectionStateEvent`（5 类型粗粒度）相比提供更细的 12 种子类，
/// 让 UI / DevTools / debug overlay 按需订阅与渲染。
///
/// ## 12 子类映射
///
/// | 事件类型 | 触发时机 | UI 展示（默认） |
/// |---------|----------|----------------|
/// | [Connecting] | 开始建立 TCP/HTTP2 连接 | "连接中" |
/// | [Connected] | HTTP2 ready + 握手 PONG 收到 | 隐藏 / 绿色对勾 |
/// | [Reconnecting] | 失败后调度重连 | "重连中" |
/// | [Disconnected] | 流关闭或用户主动断开 | "网络断开" |
/// | [Failed] | 终态失败（限流 / fatal） | "连接失败" + 重试 |
/// | [AuthInProgress] | AuthRequest 已发出 | "连接中" |
/// | [AuthDone] | AuthResponse 200 | 隐藏 |
/// | [FailedAuth] | 401/403/1101 | "连接失败" |
/// | [FailedNetwork] | DNS/TCP/TLS 错误 | "网络断开" |
/// | [HandshakeProbing] | HTTP2 ready 但 PONG 未到 | "连接中" |
/// | [InGracePeriod] | 60s 宽限期内 | "重连中" |
/// | [Recovered] | 从断开/失败恢复 | 隐藏 |
///
/// ## 不可变
///
/// 所有子类都是 immutable（`final` 字段 + `const` 构造器），
/// 满足 Dart 3 sealed class 模式匹配的穷举检查。
sealed class ConnectionEvent {
  const ConnectionEvent();
}

/// 主动断开原因（[Disconnected] 子类携带）。
enum DisconnectReason {
  /// 用户主动断开（退出登录、强制重置）。
  userInitiated,

  /// 网络丢失（connectivity_plus 离线 / TCP RST）。
  networkLost,

  /// 服务端关闭流（onDone）。
  serverClosed,

  /// 心跳 / 请求超时。
  timeout,
}

// ──────────── 基础 5 类型（必含） ────────────

/// 正在建立连接（DNS / TCP / TLS / HTTP2 ready 之前）。
class Connecting extends ConnectionEvent {
  const Connecting();
}

/// 已连接（HTTP2 ready + 握手 PONG 收到 + Auth 完成）。
class Connected extends ConnectionEvent {
  /// 连接建立成功的本地时间戳（主 Isolate 时钟）。
  final DateTime at;

  const Connected({required this.at});
}

/// 重连中（指数退避窗口内等待）。
///
/// UI 用 attempt 编号显示「第 N 次重连」，用 nextBackoff 算倒计时。
class Reconnecting extends ConnectionEvent {
  /// 当前是第几次重连（1-based）。
  final int attempt;

  /// 下一次重连前的退避时长。
  final Duration nextBackoff;

  const Reconnecting({required this.attempt, required this.nextBackoff});
}

/// 已断开（非终态，仍会尝试重连）。
///
/// 携带 [DisconnectReason] 区分触发原因，供上层决定是否提示用户。
class Disconnected extends ConnectionEvent {
  final DisconnectReason reason;

  const Disconnected({required this.reason});
}

/// 终态失败（已达 fatal 阈值或被限流，不再自动重连）。
class Failed extends ConnectionEvent {
  /// gRPC 引擎错误码（见 [GrpcErrorCode] 常量定义）。
  final int code;

  /// 人类可读的错误描述（用于日志 / debug）。
  final String message;

  const Failed({required this.code, required this.message});
}

// ──────────── 扩展 7 类型（D-05 推荐含） ────────────

/// 鉴权中（AuthRequest 已发出，等待 AuthResponse）。
class AuthInProgress extends ConnectionEvent {
  const AuthInProgress();
}

/// 鉴权完成（AuthResponse 200，token 校验通过）。
class AuthDone extends ConnectionEvent {
  /// 鉴权后的 token（冗余载荷，方便下游免回调再读 TokenManager）。
  final String token;

  const AuthDone({required this.token});
}

/// 鉴权失败（401/403/1101，token 无效或过期）。
class FailedAuth extends ConnectionEvent {
  /// gRPC 业务错误码（1101 = Token 无效 等）。
  final int code;

  const FailedAuth({required this.code});
}

/// 网络失败（DNS / TCP / TLS 层错误，无法到达服务端）。
class FailedNetwork extends ConnectionEvent {
  /// 详细错误信息（如 "DNS lookup failed" / "Connection refused"）。
  final String detail;

  /// gRPC 引擎错误码（透传自 [ConnectionStateEvent.grpcStatusCode]，默认 internalError）。
  final int code;

  const FailedNetwork({required this.detail, this.code = GrpcErrorCode.internalError});
}

/// 握手探测中（HTTP2 ready 后已发 PING，等待 PONG 5s 窗口）。
class HandshakeProbing extends ConnectionEvent {
  const HandshakeProbing();
}

/// 宽限期内（60s 伪在线，UI 显示"重连中"但仍可发请求）。
class InGracePeriod extends ConnectionEvent {
  /// 宽限期到期时间。
  final DateTime until;

  const InGracePeriod({required this.until});
}

/// 恢复（从 disconnected / failed 回到 connected，通常伴随 5 步补偿）。
class Recovered extends ConnectionEvent {
  /// 恢复时刻的本地时间戳。
  final DateTime at;

  const Recovered({required this.at});
}

/// 退避预算耗尽（D-09: 每小时 10 次重连或连续 10 次失败）。
///
/// 由 [ConnectionHealthMonitor] 在检测到 `strategy.isBlocked == true` 时 emit。
/// [ConnectionGuardService] 映射为 TopNotification.showError 通知用户。
/// 1 分钟轮询 Timer 检测窗口重置后自动恢复重连（D-10）。
class BudgetExceeded extends ConnectionEvent {
  /// 当前重试次数。
  final int retryCount;

  /// 当前窗口内重试次数。
  final int hourlyRetryCount;

  /// 阻塞原因。
  final String reason;

  const BudgetExceeded({
    required this.retryCount,
    required this.hourlyRetryCount,
    required this.reason,
  });
}