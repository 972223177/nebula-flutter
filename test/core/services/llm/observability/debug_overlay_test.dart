import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'dart:async';

import 'package:nebula_flutter/core/services/llm/observability/agent_tracer.dart';
import 'package:nebula_flutter/core/services/llm/observability/debug_overlay.dart';
import 'package:nebula_flutter/core/services/llm/observability/debug_overlay_provider.dart';
import 'package:nebula_flutter/core/services/llm/observability/in_memory_tracer.dart';
import 'package:nebula_flutter/core/services/llm/observability/trace_event.dart';
import 'package:nebula_flutter/core/theme/app_theme.dart';
import 'package:nebula_flutter/features/ai_assistant/providers/ai_assistant_tracer_provider.dart';

/// DebugOverlay 渲染测试（W2：补 UI 渲染覆盖）。
///
/// 注入 [AppTheme.dark] 以注册 [AuroraColors] 扩展，验证极光暗色派生路径不抛异常；
/// 通过 override [debugTracerProvider] 推送受控事件。
void main() {
  group('DebugOverlay', () {
    late StreamingTracer tracer;

    Future<void> pumpOverlay(WidgetTester tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [debugTracerProvider.overrideWithValue(tracer)],
          child: MaterialApp(theme: AppTheme.dark, home: const DebugOverlay()),
        ),
      );
    }

    setUp(() {
      tracer = inMemoryTracer();
    });

    testWidgets('空状态显示提示文案', (tester) async {
      await pumpOverlay(tester);
      expect(find.text('暂无 trace 事件'), findsOneWidget);
    });

    testWidgets('收到 Skill 事件后渲染 TraceCard', (tester) async {
      await pumpOverlay(tester);
      SkillTracer(tracer)
          .start('reply', version: '1.0.0', input: <String, dynamic>{'x': 1})
          .complete(<String, dynamic>{'ok': true});
      await tester.pumpAndSettle();
      expect(find.text('reply'), findsOneWidget);
      expect(find.text('暂无 trace 事件'), findsNothing);
    });

    testWidgets('错误事件标红且清空按钮可清空', (tester) async {
      await pumpOverlay(tester);
      SkillTracer(tracer).start('polish', version: '1.0.0').fail('boom');
      await tester.pumpAndSettle();
      expect(find.text('polish'), findsOneWidget);
      // 清空按钮（clear_all）清空列表，回到空状态。
      await tester.tap(find.byIcon(Icons.clear_all));
      await tester.pumpAndSettle();
      expect(find.text('polish'), findsNothing);
      expect(find.text('暂无 trace 事件'), findsOneWidget);
    });

    testWidgets('tracer 流 addError 时 UI 仍稳定', (tester) async {
      // IN-02：验证 WR-01 的 onError 处理 —— 流异常不应崩 UI。
      final erroring = _ErroringTracer();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [debugTracerProvider.overrideWithValue(erroring)],
          child: MaterialApp(theme: AppTheme.dark, home: const DebugOverlay()),
        ),
      );
      await tester.pumpAndSettle();
      erroring.emitError();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    test('aiAssistantTracerProvider 与 debugTracerProvider 共享真正 tracer 实例（非 noop）', () {
      // AI-SPEC §7：AI 助手推理链路（含 ReAct 埋点）必须写入真正的 tracer
      // （InMemoryTracer 环形缓冲），而非 AgentTracer.noop 空实现，否则 DebugOverlay
      // 无法订阅到 ReAct 的 react.turn / react.tool_call 事件。
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final aiTracer = container.read(aiAssistantTracerProvider);
      final debugTracer = container.read(debugTracerProvider);

      expect(identical(aiTracer, debugTracer), isTrue,
          reason: 'AI 助手 tracer 应共享 DebugOverlay 的 tracer 实例，才能看到真实 trace');
      expect(aiTracer, isA<StreamingTracer>(),
          reason: '应为真正 StreamingTracer（InMemoryTracer）而非 AgentTracer.noop');
    });
  });
}

final class _ErroringTracer implements StreamingTracer {
  final _ctrl = StreamController<TraceEvent>.broadcast();

  @override
  Stream<TraceEvent> get stream => _ctrl.stream;

  void emitError() => _ctrl.addError('boom');

  @override
  void reset() {}

  @override
  void trace(String event, {Map<String, dynamic>? data}) {}
}
