/// 连接指标快照值对象（Phase 27 D-05）。
///
/// 与 [ConnectionHealth] 模式一致：所有字段 `final`，`const` 构造器，
/// `copyWith` / `==` / `hashCode` / `toString` 完整实现。
///
/// 7 个字段供 DebugToolFab 连接状态面板 + LogViewer 展示：
///
/// | 字段 | 类型 | 来源 |
/// |------|------|------|
/// | [totalReconnects] | `int` | events 流 Reconnecting 事件计数 |
/// | [lastRtt] | `Duration` | ConnectionHealth.latency |
/// | [avgRtt] | `Duration` | 最近 10 次 RTT 滑动平均 |
/// | [backoffHits] | `int` | events 流 BudgetExceeded 事件计数 |
/// | [pendingPoolSize] | `int` | GrpcCaller.pendingPoolSize |
/// | [bufferSize] | `int` | GrpcCaller.bufferSize |
/// | [uptime] | `Duration` | ConnectionHealthMonitor.currentUptime |
class ConnectionMetrics {
  /// 累计重连次数（从启动开始计数）。
  final int totalReconnects;

  /// 最近一次心跳 RTT。
  final Duration lastRtt;

  /// RTT 滑动平均（最近 10 次）。
  final Duration avgRtt;

  /// 退避命中次数（BudgetExceeded 事件计数）。
  final int backoffHits;

  /// PendingPool 当前大小。
  final int pendingPoolSize;

  /// sendBuffer 当前大小。
  final int bufferSize;

  /// 当前会话持续时间。
  final Duration uptime;

  const ConnectionMetrics({
    this.totalReconnects = 0,
    this.lastRtt = Duration.zero,
    this.avgRtt = Duration.zero,
    this.backoffHits = 0,
    this.pendingPoolSize = 0,
    this.bufferSize = 0,
    this.uptime = Duration.zero,
  });

  /// 全零初始状态。
  static const initial = ConnectionMetrics();

  ConnectionMetrics copyWith({
    int? totalReconnects,
    Duration? lastRtt,
    Duration? avgRtt,
    int? backoffHits,
    int? pendingPoolSize,
    int? bufferSize,
    Duration? uptime,
  }) {
    return ConnectionMetrics(
      totalReconnects: totalReconnects ?? this.totalReconnects,
      lastRtt: lastRtt ?? this.lastRtt,
      avgRtt: avgRtt ?? this.avgRtt,
      backoffHits: backoffHits ?? this.backoffHits,
      pendingPoolSize: pendingPoolSize ?? this.pendingPoolSize,
      bufferSize: bufferSize ?? this.bufferSize,
      uptime: uptime ?? this.uptime,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ConnectionMetrics &&
          totalReconnects == other.totalReconnects &&
          lastRtt == other.lastRtt &&
          avgRtt == other.avgRtt &&
          backoffHits == other.backoffHits &&
          pendingPoolSize == other.pendingPoolSize &&
          bufferSize == other.bufferSize &&
          uptime == other.uptime;

  @override
  int get hashCode => Object.hash(
        totalReconnects,
        lastRtt,
        avgRtt,
        backoffHits,
        pendingPoolSize,
        bufferSize,
        uptime,
      );

  @override
  String toString() {
    return 'ConnectionMetrics(reconnects=$totalReconnects, '
        'lastRtt=${lastRtt.inMilliseconds}ms, '
        'avgRtt=${avgRtt.inMilliseconds}ms, '
        'backoffHits=$backoffHits, '
        'pool=$pendingPoolSize, buffer=$bufferSize, '
        'uptime=${uptime.inSeconds}s)';
  }
}
