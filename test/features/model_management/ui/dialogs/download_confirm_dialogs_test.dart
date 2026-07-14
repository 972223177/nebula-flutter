import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/features/model_management/ui/dialogs/download_confirm_dialogs.dart';

/// RamShortageDialog 渲染与关闭测试（P0-4 交互层）。
void main() {
  testWidgets('渲染标题、精确 MB 数值与关闭按钮', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () async {
              await showDialog<void>(
                context: context,
                builder: (_) => const RamShortageDialog(
                  neededMb: '993',
                  availableMb: '10',
                ),
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('运行内存不足'), findsOneWidget);
    expect(
      find.textContaining('需要约 993 MB 可用内存，当前仅 10 MB'),
      findsOneWidget,
    );
    expect(find.text('我知道了'), findsOneWidget);

    await tester.tap(find.text('我知道了'));
    await tester.pumpAndSettle();

    // 关闭后对话框销魂。
    expect(find.text('运行内存不足'), findsNothing);
  });
}
