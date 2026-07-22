import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/widgets/nebula_chat_banner.dart';

void main() {
  group('NebulaChatBanner', () {
    testWidgets('syncError type renders cloud_off icon and retry button',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: NebulaChatBanner.banner(
          type: ChatBannerType.syncError,
          message: '同步失败',
          onRetry: () {},
        ),
      ));
      await tester.pump(Duration.zero);

      expect(find.byIcon(Icons.cloud_off_outlined), findsOneWidget);
      expect(find.text('同步失败'), findsOneWidget);
      expect(find.text('重试'), findsOneWidget);
    });

    testWidgets('loading type renders CircularProgressIndicator',
        (tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: NebulaChatBanner.banner(
          type: ChatBannerType.loading,
          message: '',
        ),
      ));
      await tester.pump(Duration.zero);

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });

    testWidgets('error type renders errorContainer, icon and retry button',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: NebulaChatBanner.banner(
          type: ChatBannerType.error,
          message: '加载超时',
          onRetry: () {},
        ),
      ));
      await tester.pump(Duration.zero);

      expect(find.byIcon(Icons.error_outline), findsOneWidget);
      expect(find.text('加载超时'), findsOneWidget);
      expect(find.text('重试'), findsOneWidget);
    });

    testWidgets('error type onRetry triggers callback', (tester) async {
      var retried = false;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SizedBox(
            height: 600,
            child: NebulaChatBanner.banner(
              type: ChatBannerType.error,
              message: '加载超时',
              onRetry: () => retried = true,
            ),
          ),
        ),
      ));
      // Pump past the entrance animation to ensure widget is visible
      await tester.pump(const Duration(milliseconds: 500));

      await tester.tap(find.text('重试'));
      expect(retried, isTrue);
    });

    testWidgets('oom warning type renders memory icon and dismiss button',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: NebulaChatBanner.banner(
          type: ChatBannerType.oom,
          message: '内存紧张：AI 推理可能变慢，建议关闭其他应用',
          onDismiss: () {},
        ),
      ));
      await tester.pump(Duration.zero);

      expect(find.byIcon(Icons.memory), findsOneWidget);
      expect(find.text('关闭'), findsOneWidget);
      expect(find.text('释放内存'), findsNothing);
    });

    testWidgets('oom critical type renders recover button', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: NebulaChatBanner.banner(
          type: ChatBannerType.oom,
          message: '内存严重不足：AI 回复已暂停，请释放内存后继续',
          onDismiss: () {},
          onRecover: () {},
        ),
      ));
      await tester.pump(Duration.zero);

      expect(find.byIcon(Icons.warning_amber), findsOneWidget);
      expect(find.text('关闭'), findsOneWidget);
      expect(find.text('释放内存'), findsOneWidget);
    });

    testWidgets('respects disableAnimations (A11Y-02)', (tester) async {
      await tester.pumpWidget(MaterialApp(
        builder: (context, child) {
          return MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          );
        },
        home: NebulaChatBanner.banner(
          type: ChatBannerType.syncError,
          message: '测试',
          onRetry: () {},
        ),
      ));
      // pump zero should be enough since animation is skipped
      await tester.pump(Duration.zero);

      expect(find.text('测试'), findsOneWidget);
      expect(find.byIcon(Icons.cloud_off_outlined), findsOneWidget);
    });

    testWidgets('renders correctly in light theme', (tester) async {
      await tester.pumpWidget(MaterialApp(
        themeMode: ThemeMode.light,
        home: NebulaChatBanner.banner(
          type: ChatBannerType.syncError,
          message: '测试',
          onRetry: () {},
        ),
      ));
      await tester.pump(Duration.zero);

      expect(find.text('测试'), findsOneWidget);
    });

    testWidgets('renders correctly in dark theme', (tester) async {
      await tester.pumpWidget(MaterialApp(
        themeMode: ThemeMode.dark,
        home: NebulaChatBanner.banner(
          type: ChatBannerType.syncError,
          message: '测试',
          onRetry: () {},
        ),
      ));
      await tester.pump(Duration.zero);

      expect(find.text('测试'), findsOneWidget);
    });
  });
}
