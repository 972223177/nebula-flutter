import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/widgets/notice_box.dart';

/// 在带 Material 主题的容器中渲染 [NoticeBox]。
Widget _wrap(Widget child) => MaterialApp(
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
      ),
      home: Scaffold(body: child),
    );

void main() {
  testWidgets('error 类型 应 使用 errorContainer 背景并渲染文案与图标',
      (tester) async {
    await tester.pumpWidget(
      _wrap(
        const NoticeBox(
          type: NoticeType.error,
          icon: Icons.error_outline,
          message: '下载失败：网络异常',
        ),
      ),
    );
    expect(find.text('下载失败：网络异常'), findsOneWidget);
    expect(find.byIcon(Icons.error_outline), findsOneWidget);

    final scheme = ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
    ).colorScheme;
    final container = tester.widget<Container>(find.byType(Container).first);
    final decoration = container.decoration! as BoxDecoration;
    // 背景取 colorScheme.errorContainer，且为圆角块（无底框）。
    expect(decoration.color, scheme.errorContainer);
    expect(decoration.borderRadius, isNotNull);
    expect(decoration.border, isNull);
  });

  testWidgets('banner 变体 应 全宽并带底部边框', (tester) async {
    await tester.pumpWidget(
      _wrap(
        const NoticeBox(
          type: NoticeType.warning,
          variant: NoticeVariant.banner,
          icon: Icons.memory,
          message: '内存紧张',
        ),
      ),
    );
    final container = tester.widget<Container>(find.byType(Container).first);
    // banner 全宽。
    expect(container.constraints?.maxWidth, double.infinity);
    final decoration = container.decoration! as BoxDecoration;
    // banner 带底部分隔线、非圆角块。
    expect(decoration.border, isNotNull);
    expect(decoration.borderRadius, isNull);
  });

  testWidgets('actions 应 在文案后渲染并可点击', (tester) async {
    var tapped = false;
    await tester.pumpWidget(
      _wrap(
        NoticeBox(
          type: NoticeType.error,
          icon: Icons.error_outline,
          message: '加载失败',
          actions: [
            TextButton(
              onPressed: () => tapped = true,
              child: const Text('重试'),
            ),
          ],
        ),
      ),
    );
    final retry = find.text('重试');
    expect(retry, findsOneWidget);
    await tester.tap(retry);
    expect(tapped, isTrue);
  });

  testWidgets('success/info 类型 应 映射到对应语义色容器', (tester) async {
    final scheme = ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
    ).colorScheme;

    await tester.pumpWidget(
      _wrap(const NoticeBox(type: NoticeType.success, message: '完成')),
    );
    var decoration =
        (tester.widget<Container>(find.byType(Container).first).decoration!
            as BoxDecoration);
    expect(decoration.color, scheme.tertiaryContainer);

    await tester.pumpWidget(
      _wrap(const NoticeBox(type: NoticeType.info, message: '提示')),
    );
    decoration = (tester.widget<Container>(find.byType(Container).first)
            .decoration! as BoxDecoration);
    expect(decoration.color, scheme.secondaryContainer);
  });
}
