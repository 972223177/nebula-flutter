import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/widgets/operation_loading.dart';

void main() {
  testWidgets('点击遮罩背景应关闭 loading', (tester) async {
    final container = ProviderContainer();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Stack(
            children: [
              Text('底层内容'),
              LoadingBarrier(),
            ],
          ),
        ),
      ),
    );

    container.read(operationNotifierProvider.notifier).start('加载中');
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('加载中'), findsOneWidget);

    // 点击卡片外的背景区域（左上角）
    await tester.tapAt(const Offset(10, 10));
    await tester.pump(const Duration(milliseconds: 50));

    expect(container.read(operationNotifierProvider).isActive, isFalse);
  });

  testWidgets('点击卡片本身不应关闭 loading', (tester) async {
    final container = ProviderContainer();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Stack(
            children: [
              Text('底层内容'),
              LoadingBarrier(),
            ],
          ),
        ),
      ),
    );

    container.read(operationNotifierProvider.notifier).start('加载中');
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('加载中'), findsOneWidget);

    // 点击卡片中心，不应触发关闭
    await tester.tap(find.byType(Card));
    await tester.pump(const Duration(milliseconds: 50));

    expect(container.read(operationNotifierProvider).isActive, isTrue);
  });

  testWidgets('复现真机卡死：请求挂起遮罩卡屏时点击可关闭', (tester) async {
    final container = ProviderContainer();
    // 模拟弱网下永不返回的隐私配置请求（对应真机 getPrivacy 挂起）
    final pending = Completer<void>();

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Stack(
            children: [
              Text('底层内容'),
              LoadingBarrier(),
            ],
          ),
        ),
      ),
    );

    // 用 withLoading 包裹挂起请求：start 立即激活遮罩，finally 永不执行 → 卡屏
    final ref = container.read(Provider<Ref>((r) => r));
    unawaited(ref.withLoading(() => pending.future, '加载中'));

    await tester.pump(const Duration(milliseconds: 50));
    // 遮罩已激活且因请求挂起一直卡在屏幕上
    expect(find.text('加载中'), findsOneWidget);
    expect(container.read(operationNotifierProvider).isActive, isTrue);

    // 真机卡死场景下，现在点击背景即可关闭遮罩
    await tester.tapAt(const Offset(10, 10));
    await tester.pump(const Duration(milliseconds: 50));
    expect(container.read(operationNotifierProvider).isActive, isFalse);

    pending.complete(); // 清理挂起的 future
  });
}
