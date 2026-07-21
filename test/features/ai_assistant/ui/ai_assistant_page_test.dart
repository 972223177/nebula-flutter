import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/theme/app_theme.dart';
import 'package:nebula_flutter/features/ai_assistant/data/models/ai_chat_state.dart';
import 'package:nebula_flutter/features/ai_assistant/data/models/ai_message.dart';
import 'package:nebula_flutter/features/ai_assistant/data/models/character_role.dart';
import 'package:nebula_flutter/features/ai_assistant/providers/ai_assistant_notifier.dart';
import 'package:nebula_flutter/features/ai_assistant/providers/ai_assistant_partial_text_provider.dart';
import 'package:nebula_flutter/features/ai_assistant/providers/character_role_provider.dart';
import 'package:nebula_flutter/features/ai_assistant/ui/ai_assistant_page.dart';

/// 固定处于生成态的假 Notifier，避免引入整套推理 / 模型管理依赖。
///
/// 直接覆盖 [build] 返回 [AiGenerating]，使页面渲染出消息列表 +
/// 流式 bubble，从而可在 Widget 层验证「流式跟随」滚动行为。
class _FakeAiNotifier extends AiAssistantNotifier {
  @override
  AiChatState build() => AiGenerating(
        messages: [AiMessage.create(role: AiMessageRole.user, content: '你好')],
      );
}

final _longText = '流式生成内容 ' * 200; // 超出测试视口，使列表可滚动

ProviderContainer _makeContainer() => ProviderContainer(overrides: [
      aiAssistantNotifierProvider.overrideWith(() => _FakeAiNotifier()),
      currentCharacterProvider.overrideWithValue(const CharacterRole(
        id: 'builtin_default',
        name: '默认',
        icon: '🤖',
        description: '',
        systemPrompt: '',
        isBuiltin: true,
      )),
    ]);

ScrollController _controller(WidgetTester tester) =>
    tester.widget<ListView>(find.byType(ListView)).controller as ScrollController;

void main() {
  testWidgets('流式生成 用户贴底 应 跟随最新内容（不滚出视野）', (tester) async {
    final container = _makeContainer();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(theme: AppTheme.dark, home: const AiAssistantPage()),
      ),
    );
    await tester.pump();

    final ctl = _controller(tester);
    // 初始应落在底部（reverse 列表 offset 0 = 最新内容）。
    expect(ctl.offset, 0.0);

    // 首 chunk 到达：内容增长到超出视口。
    container.read(aiAssistantPartialTextProvider.notifier).set(_longText);
    await tester.pump();

    // 用户仍在底部（offset 0），跟随生效。
    expect(ctl.offset, 0.0, reason: '贴底时应跟随到最新内容（offset 0）');

    // 轻微上滑但仍在跟随阈值内（≤50），新 chunk 到达应被拉回底部。
    ctl.jumpTo(10);
    await tester.pump();
    container.read(aiAssistantPartialTextProvider.notifier).set(_longText * 2);
    await tester.pump();
    expect(ctl.offset, 0.0,
        reason: '阈值内（offset 10）新 chunk 应跟随回底部');
  });

  testWidgets('流式生成 用户上滑查看历史 应 不抢占滚动位置', (tester) async {
    final container = _makeContainer();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(theme: AppTheme.dark, home: const AiAssistantPage()),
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
}
