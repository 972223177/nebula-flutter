import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/theme/app_theme.dart';
import 'package:nebula_flutter/features/ai_assistant/ui/widgets/ai_input_bar.dart';

void main() {
  Widget wrap(Widget child) {
    return MaterialApp(theme: AppTheme.dark, home: Scaffold(body: child));
  }

  testWidgets(
      'onSend 完成前 widget 被 dispose → 不应访问已 dispose 的 controller（崩溃回归）',
      (tester) async {
    final completer = Completer<void>();

    await tester.pumpWidget(
      wrap(AiInputBar(onSend: (_) => completer.future)),
    );
    await tester.enterText(find.byType(TextField), 'hello');
    await tester.pump();
    await tester.tap(find.byIcon(Icons.send_rounded));
    await tester.pump();

    // onSend 仍挂起中，移除 widget 触发 State.dispose（controller.dispose）。
    await tester.pumpWidget(wrap(const SizedBox()));
    await tester.pump();

    // 完成 onSend，触发 await 之后对 controller.clear()/setState 的访问路径。
    completer.complete();
    await tester.pump();

    // 关键断言：不抛 "TextEditingController was used after being disposed"。
    expect(tester.takeException(), isNull);
  });
}

