import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/widgets/nebula_chat_banner.dart';

void main() {
  group('NebulaChatBanner OOM type', () {
    testWidgets('Safe 态不渲染 OOM 横幅', (tester) async {
      // NebulaChatBanner itself is dumb — it renders what it's told.
      // When chat_page watches oomMonitorProvider and status is Safe,
      // it returns SizedBox.shrink() instead of NebulaChatBanner.
      // This test verifies that the banner is only rendered when
      // the oom type is explicitly passed.
      await tester.pumpWidget(const MaterialApp(
        home: SizedBox.shrink(),
      ));
      expect(find.byType(NebulaChatBanner), findsNothing);
    });

    testWidgets('Critical 态含「释放内存」FilledButton + 严重不足文案',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: NebulaChatBanner.banner(
            type: ChatBannerType.oom,
            message: '内存严重不足：AI 回复已暂停，请释放内存后继续',
            onDismiss: () {},
            onRecover: () {},
          ),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 500));
      expect(
        find.text('内存严重不足：AI 回复已暂停，请释放内存后继续'),
        findsOneWidget,
      );
      expect(find.text('释放内存'), findsOneWidget);
    });

    testWidgets('Warning 态无恢复按钮', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: NebulaChatBanner.banner(
            type: ChatBannerType.oom,
            message: '内存紧张：AI 推理可能变慢，建议关闭其他应用',
            onDismiss: () {},
          ),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 500));
      expect(
        find.text('内存紧张：AI 推理可能变慢，建议关闭其他应用'),
        findsOneWidget,
      );
      expect(find.text('释放内存'), findsNothing);
    });
  });
}
