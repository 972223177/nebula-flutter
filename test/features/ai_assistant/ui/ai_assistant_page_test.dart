import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/theme/app_theme.dart';
import 'package:nebula_flutter/features/ai_assistant/data/models/ai_chat_state.dart';
import 'package:nebula_flutter/features/ai_assistant/data/models/assistant_session_model.dart';
import 'package:nebula_flutter/features/ai_assistant/providers/ai_assistant_notifier.dart';
import 'package:nebula_flutter/features/ai_assistant/providers/ai_assistant_partial_text_provider.dart';
import 'package:nebula_flutter/features/ai_assistant/ui/ai_assistant_page.dart';
import 'package:nebula_flutter/features/ai_assistant/ui/widgets/ai_input_bar.dart';

/// 固定处于生成态的假 Notifier，避免引入整套推理 / 模型管理依赖。
///
/// 直接覆盖 [build] 返回 [AiGenerating]，使页面渲染出消息列表 +
/// 流式 bubble，从而可在 Widget 层验证「流式跟随」滚动行为。
class _FakeAiNotifier extends AIAssistantNotifier {
  @override
  AiChatState build() => const AiGenerating(
        sessionId: 's1',
        character: AssistantPersona(
          id: 'builtin_default',
          userId: '0',
          name: '默认',
          avatarEmoji: '🤖',
          createdAt: 0,
        ),
        messages: [
          AssistantSessionMessage(
            id: 'u1',
            userId: '0',
            sessionId: 's1',
            role: AssistantMessageRole.user,
            content: '你好',
            createdAt: 0,
          ),
        ],
      );
}

/// PERF-05：可切换 state 的假 Notifier——在 [AiReady] 间追加消息（生成/完成
/// 外事件），验证「消息追加不触发 AiInputBar 重建」（select 派生隔离）。
class _SwitchableAiNotifier extends AIAssistantNotifier {
  AiChatState _current = const AiReady(
    sessionId: 's1',
    character: AssistantPersona(
      id: 'builtin_default',
      userId: '0',
      name: '默认',
      avatarEmoji: '🤖',
      createdAt: 0,
    ),
    messages: [
      AssistantSessionMessage(
        id: 'u1',
        userId: '0',
        sessionId: 's1',
        role: AssistantMessageRole.user,
        content: '你好',
        createdAt: 0,
      ),
    ],
  );

  @override
  AiChatState build() => _current;

  /// 追加一条消息（AiReady → AiReady，input 相关 select 派生不变）。
  void appendMessage() {
    _current = AiReady(
      sessionId: 's1',
      character: (_current as AiReady).character,
      messages: [
        ...(_current as AiReady).messages,
        const AssistantSessionMessage(
          id: 'u2',
          userId: '0',
          sessionId: 's1',
          role: AssistantMessageRole.assistant,
          content: '收到',
          createdAt: 1,
        ),
      ],
    );
    ref.invalidateSelf();
  }
}

final _longText = '流式生成内容 ' * 200; // 超出测试视口，使列表可滚动

ProviderContainer _makeContainer() => ProviderContainer(overrides: [
      aiAssistantNotifierProvider.overrideWith(() => _FakeAiNotifier()),
    ]);

ScrollController _controller(WidgetTester tester) =>
    tester.widget<ListView>(find.byType(ListView)).controller as ScrollController;

void main() {
  testWidgets('流式生成 用户贴底 应 跟随最新内容（不滚出视野）', (tester) async {
    final container = _makeContainer();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        // AI 页已 shell 化（不自带 Scaffold/AppBar，由 HomePage 提供）：测试需补 Scaffold 祖先。
        child: MaterialApp(
          theme: AppTheme.dark,
          home: const Scaffold(body: AiAssistantPage()),
        ),
      ),
    );
    await tester.pump();

    final ctl = _controller(tester);
    // 初始应落在底部（reverse 列表 offset 0 = 最新内容）。
    expect(ctl.offset, 0.0);

    // 首 chunk 到达：内容增长到超出视口。
    container.read(aiAssistantPartialTextProvider.notifier).set(_longText);
    await tester.pump();

    // 跟随是 50ms trailing 节流（PERF-06）：推进窗口后 Timer 触发跳转。
    await tester.pump(const Duration(milliseconds: 60));
    expect(ctl.offset, 0.0, reason: '贴底时应跟随到最新内容（offset 0）');

    // 轻微上滑但仍在跟随阈值内（≤50），新 chunk 到达应被拉回底部。
    ctl.jumpTo(10);
    await tester.pump();
    container.read(aiAssistantPartialTextProvider.notifier).set(_longText * 2);
    await tester.pump(const Duration(milliseconds: 60)); // 节流窗口结束
    await tester.pump();
    expect(ctl.offset, 0.0,
        reason: '阈值内（offset 10）新 chunk 应跟随回底部');
  });

  testWidgets('流式生成 用户上滑查看历史 应 不抢占滚动位置', (tester) async {
    final container = _makeContainer();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        // AI 页已 shell 化（不自带 Scaffold/AppBar，由 HomePage 提供）：测试需补 Scaffold 祖先。
        child: MaterialApp(
          theme: AppTheme.dark,
          home: const Scaffold(body: AiAssistantPage()),
        ),
      ),
    );
    await tester.pump();

    final ctl = _controller(tester);
    // 先产生可滚动的长内容。
    container.read(aiAssistantPartialTextProvider.notifier).set(_longText);
    await tester.pump();

    // 用户上滑离开底部（> 跟随阈值 50），去读历史。
    ctl.jumpTo(200);
    await tester.pump();
    expect(ctl.offset, greaterThan(50.0));

    // 新 chunk 到达：虽在生成，但不应强制把用户拉回底部。
    container.read(aiAssistantPartialTextProvider.notifier).set(_longText * 2);
    await tester.pump();

    expect(ctl.offset, greaterThan(50.0),
        reason: '用户已上滑时不抢占其滚动位置');
  });

  testWidgets('PERF-05 AiReady 间消息追加不应重建 AiInputBar（select 派生隔离）',
      (tester) async {
    final container = ProviderContainer(overrides: [
      aiAssistantNotifierProvider
          .overrideWith(() => _SwitchableAiNotifier()),
    ]);
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        // AI 页已 shell 化（不自带 Scaffold/AppBar，由 HomePage 提供）：测试需补 Scaffold 祖先。
        child: MaterialApp(
          theme: AppTheme.dark,
          home: const Scaffold(body: AiAssistantPage()),
        ),
      ),
    );
    await tester.pump();

    // 初始 AiInputBar State 实例（重建后若 State 复用则输入框内容不丢）。
    final state1 = tester.state(find.byType(AiInputBar).first);

    // AiReady 间追加消息：input 相关 select 派生（非隐藏 / 非 generating）不变。
    (container.read(aiAssistantNotifierProvider.notifier)
            as _SwitchableAiNotifier)
        .appendMessage();
    await tester.pump();

    // Body 正常响应：新消息渲染出来。
    expect(find.text('收到'), findsOneWidget,
        reason: '消息追加后列表应更新（Body 子树正常响应）');
    // 输入区 State 复用：无重建导致的输入框 State 丢失。
    final state2 = tester.state(find.byType(AiInputBar).first);
    expect(identical(state1, state2), isTrue,
        reason: 'AiReady→AiReady 消息追加不应重建输入区（select 隔离）');
  });

  // ── 激活期消费（AI 助手为常驻 tab，GoRouter 对非激活分支置 TickerMode(false)）──
  testWidgets('非激活 tab 应不渲染页面内容（激活期消费：不 watch/不 listen）', (tester) async {
    final container = _makeContainer();
    // 与 GoRouter 非激活分支包裹一致：Offstage + TickerMode(enabled: false)
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.dark,
          home: const Scaffold(
            body: TickerMode(enabled: false, child: AiAssistantPage()),
          ),
        ),
      ),
    );
    await tester.pump();

    // 页面主体（消息列表 / 输入栏）不应构建
    expect(find.byType(ListView), findsNothing,
        reason: '非激活时不应构建消息列表（避免 offstage 随流式 chunk 重建）');
    expect(find.byType(AiInputBar), findsNothing,
        reason: '非激活时不应构建输入栏');
  });

  testWidgets('切回激活（TickerMode 打开）应恢复内容渲染', (tester) async {
    final container = _makeContainer();

    Future<void> pumpWith({required bool enabled}) async {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.dark,
            home: Scaffold(
              body: TickerMode(enabled: enabled, child: const AiAssistantPage()),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    await pumpWith(enabled: false);
    expect(find.byType(AiInputBar), findsNothing);

    await pumpWith(enabled: true);
    expect(find.byType(AiInputBar), findsOneWidget,
        reason: '切回 tab 后应一帧还原内容（state 由常驻 notifier 提供）');
  });
}
