import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/widgets/loading_barrier.dart';

void main() {
  group('LoadingBarrier', () {
    testWidgets('renders child when not loading or error', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: LoadingBarrier(
          isLoading: false,
          isError: false,
          child: const Text('child content'),
        ),
      ));

      expect(find.text('child content'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('重试'), findsNothing);
    });

    testWidgets('shows loading overlay when isLoading is true', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: LoadingBarrier(
          isLoading: true,
          isError: false,
          message: '加载中...',
          child: const Text('child content'),
        ),
      ));

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('加载中...'), findsOneWidget);
      // child is still in widget tree but covered by overlay
      expect(find.text('child content'), findsOneWidget);
      expect(find.text('重试'), findsNothing);
    });

    testWidgets('shows error overlay when isError is true', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: LoadingBarrier(
          isLoading: false,
          isError: true,
          message: '出错了',
          onRetry: () {},
          child: const Text('child content'),
        ),
      ));

      expect(find.byIcon(Icons.error_outline), findsOneWidget);
      expect(find.text('出错了'), findsOneWidget);
      expect(find.text('重试'), findsOneWidget);
    });

    testWidgets('error onRetry triggers callback', (tester) async {
      var retried = false;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SizedBox(
            height: 600,
            child: LoadingBarrier(
              isLoading: false,
              isError: true,
              message: '错误',
              onRetry: () => retried = true,
              child: const Text('child content'),
            ),
          ),
        ),
      ));

      await tester.tap(find.text('重试'));
      expect(retried, isTrue);
    });

    testWidgets('no retry button when onRetry is null', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: LoadingBarrier(
          isLoading: false,
          isError: true,
          message: '错误',
          child: const Text('child content'),
        ),
      ));

      expect(find.text('重试'), findsNothing);
    });
  });
}
