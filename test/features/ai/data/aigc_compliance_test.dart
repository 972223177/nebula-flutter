import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/features/ai/data/output_filter.dart';
import 'package:nebula_flutter/features/ai/data/smart_reply_service.dart';
import 'package:nebula_flutter/features/ai/providers/chat_input_controller_provider.dart';
import 'package:nebula_flutter/features/ai/providers/smart_reply_provider.dart';
import 'package:nebula_flutter/features/ai/providers/smart_reply_state.dart';
import 'package:nebula_flutter/features/ai/ui/smart_reply_bar.dart';
import 'package:nebula_flutter/features/model_management/ui/dialogs/first_auth_dialog.dart';

/// 强制返回指定 state 的假 Notifier（仅测试 applyCandidate 的填入行为）。
class _FakeSmartReplyNotifier extends SmartReplyNotifier {
  _FakeSmartReplyNotifier(this._forced, super.conversationId);

  final SmartReplyState _forced;

  @override
  SmartReplyState build() => _forced;
}

void main() {
  group('QUAL-05 AIGC 合规静态断言', () {
    testWidgets('面板底部 AIGC 标识 应 常驻「AI」由 AI 生成，仅供参考',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: SmartReplyAiTag())),
      );
      expect(find.text('「AI」由 AI 生成，仅供参考'), findsOneWidget);
    });

    testWidgets('首次授权 Dialog 应 声明本地运行且不上传', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: FirstAuthDialog())),
      );
      // 隐私声明文案（first_auth_dialog.dart）。
      expect(find.textContaining('本地运行'), findsOneWidget);
      expect(find.textContaining('不上传'), findsOneWidget);
    });

    test('applyCandidate 应 将候选原文填入输入框（不带 [AI] 前缀）', () {
      final container = ProviderContainer(
        overrides: [
          smartReplyProvider.overrideWith2(
            (id) => _FakeSmartReplyNotifier(
              const SmartReplyIdle(ReplyMode.contextReply),
              id,
            ),
          ),
          chatInputControllerProvider('c1')
              .overrideWithValue(TextEditingController()),
        ],
      );
      final notifier = container.read(smartReplyProvider('c1').notifier);
      notifier.applyCandidate('回复一');

      final text = container.read(chatInputControllerProvider('c1')).text;
      expect(text, '回复一');
      expect(text, isNot(contains('[AI]')));
      expect(text, isNot(contains('AI」')));
    });

    test('OutputFilter 应 将命中敏感词打码为星号', () async {
      final f = OutputFilter(initialWords: ['敏感词']);
      final out = await f.filter('这是敏感词内容');

      expect(out, isNot(contains('敏感词')));
      expect(out, contains('*'));
    });
  });
}
