/// 批次②角色入口组件测试：
/// - `AiAssistantCenterTabButton`（底部导航中间浮起圆钮）：emoji 展示 / 空 emoji
///   兜底 / 单击切 tab / 长按打开角色面板；
/// - `AiAssistantPersonaAction`（AI 页 AppBar 人格按钮）：emoji 展示 / 点击开面板。
///
/// 面板打开断言用固定帧 `pump()`（面板内含可滚动内容，避免 pumpAndSettle 超时）。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:nebula_flutter/core/utils/providers.dart'
    show sharedPreferencesProvider;
import 'package:nebula_flutter/features/ai_assistant/data/models/assistant_session_model.dart';
import 'package:nebula_flutter/features/ai_assistant/providers/persona_provider.dart'
    show currentPersonaProvider, personaListProvider;
import 'package:nebula_flutter/features/ai_assistant/ui/widgets/ai_assistant_center_tab_button.dart';
import 'package:nebula_flutter/features/ai_assistant/ui/widgets/ai_assistant_persona_action.dart';

const _persona = AssistantPersona(
  id: 'p1',
  userId: '0',
  name: '星野',
  avatarEmoji: '✨',
  createdAt: 0,
);

const _emptyEmojiPersona = AssistantPersona(
  id: 'p2',
  userId: '0',
  name: '无 emoji',
  avatarEmoji: '',
  createdAt: 0,
);

Future<void> _pumpEntry(
  WidgetTester tester,
  Widget entry, {
  AssistantPersona persona = _persona,
}) async {
  SharedPreferences.setMockInitialValues({});
  final sp = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(sp),
        personaListProvider.overrideWith((ref) async => [persona]),
        currentPersonaProvider.overrideWith((ref) async => persona),
      ],
      child: MaterialApp(
        home: Scaffold(body: Center(child: entry)),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  group('AiAssistantCenterTabButton', () {
    testWidgets('应展示当前人格 emoji', (tester) async {
      await _pumpEntry(
        tester,
        AiAssistantCenterTabButton(selected: false, onTap: () {}),
      );

      expect(find.text('✨'), findsOneWidget);
    });

    testWidgets('人格 emoji 为空应回落 🤖（存量人格防御）', (tester) async {
      await _pumpEntry(
        tester,
        AiAssistantCenterTabButton(selected: false, onTap: () {}),
        persona: _emptyEmojiPersona,
      );

      expect(find.text('🤖'), findsOneWidget);
    });

    testWidgets('单击应触发 onTap（切 tab）', (tester) async {
      var taps = 0;
      await _pumpEntry(
        tester,
        AiAssistantCenterTabButton(selected: false, onTap: () => taps++),
      );

      await tester.tap(find.byType(AiAssistantCenterTabButton));
      await tester.pump();

      expect(taps, 1);
    });

    testWidgets('长按应打开角色选择面板', (tester) async {
      await _pumpEntry(
        tester,
        AiAssistantCenterTabButton(selected: true, onTap: () {}),
      );

      await tester.longPress(find.byType(AiAssistantCenterTabButton));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('选择角色'), findsOneWidget,
          reason: '长按中心圆钮应弹出角色面板（与 AppBar 人格按钮共用入口）');
    });
  });

  group('AiAssistantPersonaAction', () {
    testWidgets('应展示当前人格 emoji 且 tooltip 为「切换角色」', (tester) async {
      await _pumpEntry(tester, const AiAssistantPersonaAction());

      expect(find.text('✨'), findsOneWidget);
      expect(find.byTooltip('切换角色'), findsOneWidget);
    });

    testWidgets('点击应打开角色选择面板（显式入口）', (tester) async {
      await _pumpEntry(tester, const AiAssistantPersonaAction());

      await tester.tap(find.byType(AiAssistantPersonaAction));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('选择角色'), findsOneWidget);
    });
  });
}
