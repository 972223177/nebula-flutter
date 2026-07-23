/// 连接健康状态值对象（Phase 22 决策 D-11）。
///
/// ## 设计
///
/// `ConnectionHealth` 是 `ConnectionHealthMonitor` 对外暴露的不可变快照值对象，
/// 包含 10 个字段的完整集（基础 3 + 扩展 4 + 诊断 3）。
///
/// ## 字段分类
///
/// | 类别 | 字段 | 类型 | 来源 |
/// |------|------|------|------|
/// | 基础 | [latency] | `Duration` | ConnectionHealthMonitor（最近一次 RTT） |
/// | 基础 | [lastHeartbeat] | `DateTime?` | ConnectionHealthMonitor（最后 PONG） |
/// | 基础 | [reconnectCount] | `int` | ReconnectStrategy |
/// | 扩展 | [uptime] | `Duration` | 连接建立时间 - 当前时间 |
/// | 扩展 | [consecutiveFailures] | `int` | ReconnectStrategy |
/// | 扩展 | [isInGrace] | `bool` | ReconnectStrategy 宽限期 |
/// | 扩展 | [lastReconnectAt] | `DateTime?` | ReconnectStrategy |
/// | 诊断 | [lastError] | `({int code, String message})?` | GrpcConnection 错误回调 |
/// | 诊断 | [healthScore] | `int` (0-100) | 综合计算 |
/// | 诊断 | [isAuthExpired] | `bool` | token TTL 检测 |
///
/// ## 不可变
///
/// 所有字段 `final`，提供 `const` 构造器、自定义 `==` / `hashCode` / `toString`，
/// 保证下游可安全用作 `Map` key 或 `==` 比较。
class ConnectionHealth {
  /// 最近一次 RTT（请求 → 响应耗时）。
  ///
  /// 未知时为 [Duration.zero]，不暴露 `null` 简化 UI 处理。
  final Duration latency;

  /// 最后一次收到 PONG 的本地时间戳。
  /// 未收到过任何 PONG 时为 `null`。
  final DateTime? lastHeartbeat;

  /// 累计重连次数（`0` 表示首次连接未重连过）。
  final int reconnectCount;

  /// 当前会话持续时间（最近一次 connected → now）。
  ///
  /// 由 [ConnectionHealthCalculator.resetUptime] 在建立连接时设置锚点，
  /// UI 通过 `now - connectedAt` 计算并 `copyWith` 回来。
  final Duration uptime;

  /// 连续失败次数（成功事件触发 [ConnectionHealthCalculator.resetFailures] 清零）。
  final int consecutiveFailures;

  /// 是否处于 60s 宽限期内（伪在线，不自动重连）。
  final bool isInGrace;

  /// 上一次重连成功的本地时间戳，首次连接成功后为 `null`。
  final DateTime? lastReconnectAt;

  /// 最后一次错误信息（gRPC 引擎错误码 + 描述）。
  ///
  /// 用 record `({int code, String message})` 表达键值对，
  /// 比额外定义 `GrpcErrorRecord` 类更轻量。
  final ({int code, String message})? lastError;

  /// 综合健康评分 [0, 100]，由 [ConnectionHealthCalculator.computeHealthScore] 计算。
  ///
  /// `100` = 最佳（低延迟 + 零失败 + 不在宽限期），
  /// `0` = 最差（高延迟 + 多次失败 + 在宽限期）。
  final int healthScore;

  /// Token 是否已过期（鉴权失败 / TTL 到期）。
  final bool isAuthExpired;

  const ConnectionHealth({
    this.latency = Duration.zero,
    this.lastHeartbeat,
    this.reconnectCount = 0,
    this.uptime = Duration.zero,
    this.consecutiveFailures = 0,
    this.isInGrace = false,
    this.lastReconnectAt,
    this.lastError,
    this.healthScore = 100,
    this.isAuthExpired = false,
  });

  /// 初始状态：未连接 / 无错误 / 满分。
  ///
  /// 用于 `ConnectionHealthMonitor` 启动时的初始 Provider 值，
  /// 也用于测试基线对比。
  static const initial = ConnectionHealth();

  /// 用于重建当前实例（字段替换）。
  ///
  /// 命名沿用 Riverpod 惯例（`state.copyWith`），返回新实例，
  /// 原实例不可变保留 — 符合 Dart 3 value object 模式。
  ConnectionHealth copyWith({
    Duration? latency,
    Object? lastHeartbeat = _sentinel,
    int? reconnectCount,
    Duration? uptime,
    int? consecutiveFailures,
    bool? isInGrace,
    Object? lastReconnectAt = _sentinel,
    Object? lastError = _sentinel,
    int? healthScore,
    bool? isAuthExpired,
  }) {
    return ConnectionHealth(
      latency: latency ?? this.latency,
      lastHeartbeat: identical(lastHeartbeat, _sentinel)
          ? this.lastHeartbeat
          : lastHeartbeat as DateTime?,
      reconnectCount: reconnectCount ?? this.reconnectCount,
      uptime: uptime ?? this.uptime,
      consecutiveFailures: consecutiveFailures ?? this.consecutiveFailures,
      isInGrace: isInGrace ?? this.isInGrace,
      lastReconnectAt: identical(lastReconnectAt, _sentinel)
          ? this.lastReconnectAt
          : lastReconnectAt as DateTime?,
      lastError: identical(lastError, _sentinel)
          ? this.lastError
          : lastError as ({int code, String message})?,
      healthScore: healthScore ?? this.healthScore,
      isAuthExpired: isAuthExpired ?? this.isAuthExpired,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! ConnectionHealth) return false;
    return latency == other.latency &&
        lastHeartbeat == other.lastHeartbeat &&
        reconnectCount == other.reconnectCount &&
        uptime == other.uptime &&
        consecutiveFailures == other.consecutiveFailures &&
        isInGrace == other.isInGrace &&
        lastReconnectAt == other.lastReconnectAt &&
        lastError?.code == other.lastError?.code &&
        lastError?.message == other.lastError?.message &&
        healthScore == other.healthScore &&
        isAuthExpired == other.isAuthExpired;
  }

  @override
  int get hashCode => Object.hash(
        latency,
        lastHeartbeat,
        reconnectCount,
        uptime,
        consecutiveFailures,
        isInGrace,
        lastReconnectAt,
        lastError?.code,
        lastError?.message,
        healthScore,
        isAuthExpired,
      );

  @override
  String toString() => 'ConnectionHealth(latency: $latency, '
      'lastHeartbeat: $lastHeartbeat, reconnectCount: $reconnectCount, '
      'uptime: $uptime, consecutiveFailures: $consecutiveFailures, '
      'isInGrace: $isInGrace, lastReconnectAt: $lastReconnectAt, '
      'lastError: $lastError, healthScore: $healthScore, '
      'isAuthExpired: $isAuthExpired)';
}

/// `copyWith` 中用于区分"未传参"和"显式传 null"的 sentinel。
const Object _sentinel = Object();