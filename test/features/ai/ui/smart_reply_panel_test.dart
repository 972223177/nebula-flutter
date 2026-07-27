import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/theme/app_theme.dart';
import 'package:nebula_flutter/features/ai/data/smart_reply_service.dart';
import 'package:nebula_flutter/features/ai/providers/chat_input_controller_provider.dart';
import 'package:nebula_flutter/features/ai/providers/smart_reply_provider.dart';
import 'package:nebula_flutter/features/ai/providers/smart_reply_state.dart';
import 'package:nebula_flutter/features/ai/ui/smart_reply_panel.dart';

/// 固定处于 idle（输入框为空，mode=inputPolish）态的假 Notifier，隔离真实
/// 生成 / 模型依赖，仅用于验证面板「去输入」交互：打开即呈 idlePolish、关闭
/// 置 idle。
class _FakeSmartReplyNotifier extends SmartReplyNotifier {
  _FakeSmartReplyNotifier(super.conversationId);

  @override
  SmartReplyState build() => const SmartReplyIdle(ReplyMode.inputPolish);

  @override
  void openPanel() => state = const SmartReplyIdle(ReplyMode.inputPolish);

  @override
  void closePanel() => state = const SmartReplyIdle(ReplyMode.inputPolish);
}

void main() {
  testWidgets('方案A 空输入时「去输入」应关闭面板并聚焦聊天输入框',
      (tester) async {
    final inputFocus = FocusNode();
    const conversationId = 'conv_test';

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          smartReplyProvider(conversationId)
              .overrideWith(() => _FakeSmartReplyNotifier(conversationId)),
          chatInputFocusProvider(conversationId).overrideWithValue(inputFocus),
        ],
        child: MaterialApp(
          theme: AppTheme.dark,
          home: Scaffold(
            body: Column(
              children: [
                Builder(
                  builder: (context) => ElevatedButton(
                    onPressed: () => showSmartReplyPanel(
                      context,
                      conversationId: conversationId,
                    ),
                    child: const Text('open'),
                  ),
                ),
                // 模拟聊天输入框：把被 override 的 focusNode 挂到真实 widget 上，
                // 否则 requestFocus 对未 attached 的节点无效（无法验证 hasFocus）。
                Focus(focusNode: inputFocus, child: const SizedBox.shrink()),
              ],
            ),
          ),
        ),
      ),
    );

    // 打开面板 → idlePolish 提示「去输入 ›」可见，输入框尚未聚焦
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('去输入 ›'), findsOneWidget);
    expect(inputFocus.hasFocus, isFalse);

    // 点击「去输入」→ 面板关闭 + 焦点交回聊天输入框（弹出键盘）
    await tester.tap(find.text('去输入 ›'));
    await tester.pumpAndSettle();
    expect(find.text('去输入 ›'), findsNothing);
    expect(inputFocus.hasFocus, isTrue);
  });
}
