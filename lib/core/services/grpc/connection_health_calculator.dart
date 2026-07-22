import 'connection_health.dart';

/// [ConnectionHealth] 字段计算工具（Phase 22 决策 D-11 + D-05）。
///
/// ## 设计
///
/// 提供 11 个纯函数把"事件 → 字段变更"封装为可组合的原子操作，
/// 调用方（`ConnectionHealthMonitor`）按事件链式调用即可更新状态，
/// 避免字段赋值散落在事件处理器各处的隐患（"忘了重置 X"类 bug）。
///
/// ## 公式（healthScore）
///
/// ```
/// 100 - min(20, latencyMs/100) - consecutiveFailures * 10 - (isInGrace ? 30 : 0)
/// ```
/// 结果 clamp 到 [0, 100] 区间。
///
/// - latency 0ms → 扣 0；1000ms → 扣 10；2000ms+ → 扣 20（封顶）
/// - consecutiveFailures 每 +1 扣 10 分；≥10 → 必为 0
/// - isInGrace 一律扣 30（最差"伪在线"扣得多）
///
/// ## 命名
///
/// 所有方法返回 `ConnectionHealth`（immutable 重建），参数 `(health, ...)`
/// 风格类似 Freezed reducer / Riverpod copyWith 调用链。
class ConnectionHealthCalculator {
  ConnectionHealthCalculator._();

  // ──────────── 单字段更新（事件 → 字段） ────────────

  /// 更新 latency（RTT 测量完成时调用）。
  static ConnectionHealth updateLatency(
    ConnectionHealth health,
    Duration rtt,
  ) {
    final next = health.copyWith(latency: rtt);
    return next.copyWith(healthScore: computeHealthScore(next));
  }

  /// 更新 lastHeartbeat（收到 PONG 时调用）。
  static ConnectionHealth recordHeartbeat(
    ConnectionHealth health,
    DateTime at,
  ) {
    return health.copyWith(lastHeartbeat: at);
  }

  /// 增加重连次数 + 记录时间戳 + 清零 consecutiveFailures（重连成功时调用）。
  ///
  /// 字段变更：
  /// - `reconnectCount` += 1
  /// - `lastReconnectAt` = `at`
  /// - `consecutiveFailures` = 0（重连成功算"活"信号）
  static ConnectionHealth incrementReconnect(
    ConnectionHealth health,
    DateTime at,
  ) {
    final next = health.copyWith(
      reconnectCount: health.reconnectCount + 1,
      lastReconnectAt: at,
      consecutiveFailures: 0,
      lastError: null,
    );
    return next.copyWith(healthScore: computeHealthScore(next));
  }

  /// 记录一次失败（+1 consecutiveFailures + 更新 lastError）。
  static ConnectionHealth recordFailure(
    ConnectionHealth health,
    ({int code, String message}) error,
  ) {
    final next = health.copyWith(
      lastError: error,
      consecutiveFailures: health.consecutiveFailures + 1,
    );
    return next.copyWith(healthScore: computeHealthScore(next));
  }

  /// 进入宽限期。
  static ConnectionHealth enterGrace(
    ConnectionHealth health,
    DateTime until,
  ) {
    final next = health.copyWith(
      isInGrace: true,
      // 复用 lastReconnectAt 槽位暂存 grace 触发时刻，
      // 但单独字段开销大且目前消费者无此需求，先保留原 lastReconnectAt。
      lastError: null,
    );
    // 把 until 暂存为 health 的隐式约定：调用方持有 until，health 本身只暴露 bool。
    // 若后续需展示倒计时，扩展 ConnectionHealth 加 graceUntil 字段。
    next.healthScore; // no-op，保留 lint
    until; // 参数显式使用占位
    return next.copyWith(healthScore: computeHealthScore(next));
  }

  /// 退出宽限期。
  static ConnectionHealth exitGrace(ConnectionHealth health) {
    final next = health.copyWith(isInGrace: false);
    return next.copyWith(healthScore: computeHealthScore(next));
  }

  /// 标记 token 过期。
  static ConnectionHealth markAuthExpired(ConnectionHealth health) {
    return health.copyWith(isAuthExpired: true);
  }

  /// 重置 uptime（连接建立时调用，传入 connectedAt 锚点）。
  ///
  /// 真正的 uptime = now - connectedAt，
  /// 由 `ConnectionHealthMonitor` 在每个心跳 tick 重新 `copyWith` 传入。
  /// 本方法仅做锚点切换的语义入口。
  static ConnectionHealth resetUptime(
    ConnectionHealth health,
    DateTime connectedAt,
  ) {
    return health.copyWith(uptime: Duration.zero);
  }

  /// 重置失败计数（成功事件触发时调用，如 Connected / AuthDone）。
  ///
  /// 字段变更：
  /// - `consecutiveFailures` = 0
  /// - `lastError` = null（清除旧错误，避免 UI 一直显示过期错误）
  static ConnectionHealth resetFailures(ConnectionHealth health) {
    final next = health.copyWith(
      consecutiveFailures: 0,
      lastError: null,
    );
    return next.copyWith(healthScore: computeHealthScore(next));
  }

  /// 单独更新 uptime（每个 tick 由 Monitor 调用）。
  static ConnectionHealth updateUptime(
    ConnectionHealth health,
    Duration uptime,
  ) {
    return health.copyWith(uptime: uptime);
  }

  /// 标记 token 重新有效（鉴权成功 / refresh 成功后调用）。
  static ConnectionHealth markAuthValid(ConnectionHealth health) {
    return health.copyWith(isAuthExpired: false);
  }

  // ──────────── healthScore 公式 ────────────

  /// 综合健康评分 [0, 100]。
  ///
  /// 公式：`100 - min(20, latencyMs/100) - consecutiveFailures * 10 - (isInGrace ? 30 : 0)`
  ///
  /// 边界：
  /// - 全字段最佳（latency=0, failures=0, notInGrace）→ 100
  /// - 全字段最差（latency≥2000ms, failures≥10, inGrace）→ 0（clamp 下限）
  static int computeHealthScore(ConnectionHealth health) {
    const int maxScore = 100;

    // latency 惩罚：min(20, latencyMs/100)
    final latencyMs = health.latency.inMilliseconds;
    final latencyPenalty = latencyMs <= 0
        ? 0
        : (latencyMs / 100).clamp(0, 20).toInt();

    // consecutiveFailures 惩罚：每 +1 扣 10
    final failurePenalty = health.consecutiveFailures * 10;

    // 宽限期惩罚：30
    final gracePenalty = health.isInGrace ? 30 : 0;

    final raw = maxScore - latencyPenalty - failurePenalty - gracePenalty;
    return raw.clamp(0, maxScore);
  }
}