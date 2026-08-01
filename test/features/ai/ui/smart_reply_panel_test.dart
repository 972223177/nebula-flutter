import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/theme/app_theme.dart';
import 'package:nebula_flutter/features/ai/data/smart_reply_service.dart';
import 'package:nebula_flutter/features/ai/providers/ai_context_pref_provider.dart';
import 'package:nebula_flutter/features/ai/providers/smart_reply_provider.dart';
import 'package:nebula_flutter/features/ai/providers/smart_reply_state.dart';
import 'package:nebula_flutter/features/ai/ui/smart_reply_panel.dart';
import 'package:nebula_flutter/features/chat/providers/chat_notifier.dart';

/// 固定处于 Ready（候选列表，contextReply 模式）的假 Notifier，隔离真实
/// 生成 / 模型依赖，仅用于验证内嵌面板的候选 chip 渲染与 onCandidateApplied 回调。
class _FakeSmartReplyNotifier extends SmartReplyNotifier {
  _FakeSmartReplyNotifier(super.conversationId);

  @override
  SmartReplyState build() => const SmartReplyReady(
        [
          SmartReplyCandidate(text: '好的，下午3点见', index: 0),
          SmartReplyCandidate(text: '可以，我准时到', index: 1),
        ],
        ReplyMode.contextReply,
      );

  @override
  void applyCandidate(String text) {}
}

/// 固定处于 Idle（inputPolish 模式）的假 Notifier，验证内嵌面板 Idle 态隐藏。
class _IdleNotifier extends SmartReplyNotifier {
  _IdleNotifier(super.conversationId);

  @override
  SmartReplyState build() => const SmartReplyIdle(ReplyMode.inputPolish);
}

/// 假 AiContextPref：默认启用上下文（`false`），避免级联到 AppInit/auth。
class _FakeAiContextPrefNotifier extends AiContextPrefNotifier {
  @override
  bool build() => false;
}

/// 假 ChatNotifier：返回 [ChatLoading]，供 `_CompactModeSwitch` 读 history 用
/// （避免级联到真实 dao/auth）。
class _FakeChatNotifier extends ChatNotifier {
  _FakeChatNotifier(super.conversationId);

  @override
  ChatState build() => ChatLoading(
        conversationId: conversationId,
        displayTitle: conversationId,
      );
}

void main() {
  testWidgets('SmartReplyPanel 渲染候选单行 chip + 模式切换（内嵌紧凑条）',
      (tester) async {
    const conversationId = 'conv_test';

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          smartReplyProvider(conversationId)
              .overrideWith(() => _FakeSmartReplyNotifier(conversationId)),
          aiContextPrefProvider.overrideWith(_FakeAiContextPrefNotifier.new),
          chatNotifierProvider(conversationId)
              .overrideWith(() => _FakeChatNotifier(conversationId)),
        ],
        child: MaterialApp(
          theme: AppTheme.dark,
          home: const Scaffold(
            body: SmartReplyPanel(conversationId: 'conv_test'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 候选 chip 渲染（单行横向滚动）。
    expect(find.text('好的，下午3点见'), findsOneWidget,
        reason: '候选 chip 应渲染');
    expect(find.text('可以，我准时到'), findsOneWidget,
        reason: '候选 chip 应渲染');
    // 模式切换「建议 / 润色」段渲染。
    expect(find.text('建议'), findsOneWidget);
    expect(find.text('润色'), findsOneWidget);
    // AIGC 合规标识渲染。
    expect(find.textContaining('AI 生成'), findsOneWidget);
  });

  testWidgets('点击候选 chip 应触发 onCandidateApplied 回调', (tester) async {
    const conversationId = 'conv_test';
    var applied = 0;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          smartReplyProvider(conversationId)
              .overrideWith(() => _FakeSmartReplyNotifier(conversationId)),
          aiContextPrefProvider.overrideWith(_FakeAiContextPrefNotifier.new),
          chatNotifierProvider(conversationId)
              .overrideWith(() => _FakeChatNotifier(conversationId)),
        ],
        child: MaterialApp(
          theme: AppTheme.dark,
          home: Scaffold(
            body: SmartReplyPanel(
              conversationId: conversationId,
              onCandidateApplied: () => applied++,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('好的，下午3点见'));
    await tester.pumpAndSettle();

    expect(applied, 1, reason: '候选点击应触发外层面板收起回调');
  });

  testWidgets('Idle 态面板容器仍渲染，显示激活态占位行 + AIGC 标签',
      (tester) async {
    const conversationId = 'conv_test';

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          smartReplyProvider(conversationId)
              .overrideWith(() => _IdleNotifier(conversationId)),
          aiContextPrefProvider.overrideWith(_FakeAiContextPrefNotifier.new),
          chatNotifierProvider(conversationId)
              .overrideWith(() => _FakeChatNotifier(conversationId)),
        ],
        child: MaterialApp(
          theme: AppTheme.dark,
          home: const Scaffold(
            body: SmartReplyPanel(conversationId: 'conv_test'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 回归保护：Idle 态下面板容器必须仍渲染（height > 0），保证 ChatInputBar
    // 位置稳定不被错位顶起；同时内部渲染"AI 已就绪"激活态占位行 + AIGC 标签，
    // 避免出现"仅 AIGC 标签的孤儿空面板"或"panel 完全隐藏但 input bar 被顶"
    // 两种旧 bug 形态。
    expect(find.byType(SmartReplyPanel), findsOneWidget);
    final panelSize = tester.getSize(find.byType(SmartReplyPanel));
    expect(panelSize.height, greaterThan(0),
        reason: 'Idle 态 SmartReplyPanel 容器必须仍占据空间（避免 ChatInputBar 错位）');

    // 模式切换 / 候选均不渲染（仍由 _Body 内部 guard）。
    expect(find.text('建议'), findsNothing,
        reason: 'Idle 态下模式切换不渲染');
    expect(find.text('好的，下午3点见'), findsNothing,
        reason: 'Idle 态下候选不渲染');

    // 激活态占位行渲染（"AI 已就绪，输入内容以获取建议"）。
    expect(find.textContaining('AI 已就绪'), findsOneWidget,
        reason: 'Idle 态应显示激活态占位行');

    // AIGC 合规标识仍渲染（panel 常驻底部）。
    expect(find.textContaining('AI 生成'), findsOneWidget,
        reason: 'Idle 态 AIGC 标签仍渲染');
  });
}
