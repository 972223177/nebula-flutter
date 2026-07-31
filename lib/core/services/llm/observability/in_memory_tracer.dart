/// 内存版 [StreamingTracer]（Phase 5 / OBS-01）。
///
/// 环形缓冲最近 [capacity] 条事件，经广播流实时推送。开发者模式（DebugOverlay）
/// 默认使用此实现。本文件为纯 Dart，**不 import package:flutter**。
library;

import 'dart:async';

import 'package:nebula_flutter/core/services/llm/observability/agent_tracer.dart';
import 'package:nebula_flutter/core/services/llm/observability/trace_event.dart';

/// 内存 tracer：环形缓冲 + 广播流。
final class InMemoryTracer extends Object implements StreamingTracer {
  /// 默认缓冲上限（§16.1.1 初版约定）。
  static const int defaultCapacity = 100;

  final int capacity;
  final List<TraceEvent> _buffer = <TraceEvent>[];
  final StreamController<TraceEvent> _controller =
      StreamController<TraceEvent>.broadcast();

  InMemoryTracer({this.capacity = defaultCapacity});

  @override
  Stream<TraceEvent> get stream => _controller.stream;

  @override
  void reset() {
    // 仅清空内存缓冲；流保持开启（已发出的历史事件不撤回，仍供新订阅者接收
    // 后续事件），避免关闭 StreamController 导致后续订阅失败。
    _buffer.clear();
  }

  @override
  void trace(String event, {Map<String, dynamic>? data}) {
    _add(_eventFrom(event, data));
  }

  TraceEvent _eventFrom(String event, Map<String, dynamic>? data) {
    final embedded = data?['__traceEvent'] as Map<String, dynamic>?;
    if (embedded != null) return TraceEvent.fromJson(embedded);
    // 非 Skill 的裸 trace 归为 AgentTraceEvent（stage = event 名）。
    return AgentTraceEvent(
      timestamp: DateTime.now(),
      stage: event,
      elapsedMs: 0,
    );
  }

  void _add(TraceEvent ev) {
    _buffer.add(ev);
    if (_buffer.length > capacity) {
      _buffer.removeAt(0);
    }
    if (!_controller.isClosed) {
      _controller.add(ev);
    }
  }
}

/// 顶层工厂（替代 [AgentTracer] 工厂构造，避免跨文件循环依赖；详见 PLAN §A1）。
StreamingTracer inMemoryTracer({
  int capacity = InMemoryTracer.defaultCapacity,
}) =>
    InMemoryTracer(capacity: capacity);
