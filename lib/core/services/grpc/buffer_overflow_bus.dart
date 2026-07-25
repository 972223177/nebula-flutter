// lib/core/services/grpc/buffer_overflow_bus.dart
//
// §3 W2 SendBuffer metrics 计数器基础设施。
//
// 背景：SendBuffer 满了时，GrpcCaller 按 _overflowStrategy 决定 dropOldest / rejectNew，
// 之前仅在 log.info 记录，metrics 中无对应计数器，DebugToolFab / LogViewer 无法展示。
//
// 修复：把 SendBuffer 溢出事件用 broadcast Stream 单例转发，
// ConnectionMetricsNotifier subscribe 后累加到 state。
//
// 设计选择（不注入到 GrpcCaller 构造函数）：
// - GrpcCaller 注入 callback 会引入循环依赖（grpcCallerProvider 已被
//   connectionMetricsProvider 依赖，metrics 注入回 caller 会形成闭环）。
// - 单例 broadcast Stream 避免依赖关系，GrpcCaller 直接调静态方法，
//   ConnectionMetricsNotifier build() 中 subscribe。
//
// 关联：code_review_phase22-27_connection.md §3 W2 + §5 B1
import 'dart:async';

/// SendBuffer 溢出时的处理策略（与 [BufferedRequest] 配置对齐）。
enum BufferOverflowKind {
  /// dropOldest 策略：丢掉最老请求让出空间
  dropOldest,

  /// rejectNew 策略：直接拒绝新请求返回 bufferFull
  rejectNew,
}

/// SendBuffer 溢出事件总线（单例）。
///
/// 全局唯一 [BufferOverflowBus.instance]，提供：
/// - [stream] 广播流，ConnectionMetricsNotifier 等订阅者监听
/// - [emit] 静态方法，GrpcCaller 在 overflow 分支调用
///
/// lifecycle：单例随进程生命周期，应用退出时 GC。bus 内部 StreamController 不
/// 显式关闭（与 GrpcConnection 的 StreamController 一致），不持有外部资源。
class BufferOverflowBus {
  BufferOverflowBus._();
  static final BufferOverflowBus instance = BufferOverflowBus._();

  final _controller = StreamController<BufferOverflowKind>.broadcast();

  /// 订阅流（仅供 metrics 累加，外部业务不推荐直接订阅）。
  Stream<BufferOverflowKind> get stream => _controller.stream;

  /// 发送一次溢出事件。
  ///
  /// 静态便捷方法，等价于 [BufferOverflowBus.instance].emit。
  static void emit(BufferOverflowKind kind) => instance._emit(kind);

  /// 实例方法（便于测试：可注入 mock bus）。
  void _emit(BufferOverflowKind kind) {
    if (!_controller.isClosed) _controller.add(kind);
  }
}
