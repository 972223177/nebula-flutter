import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/app/app_shell.dart';

void main() {
  testWidgets('NebulaApp 构造不抛异常', (tester) async {
    // NebulaApp 内部使用 GoRouter + ref，需要 Riverpod ProviderScope。
    // main() 启动时由 ProviderContainer + UncontrolledProviderScope 提供，
    // 测试中手动创建 ProviderContainer 模拟此根作用域。
    final c = ProviderContainer();
    addTearDown(c.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(container: c, child: const NebulaApp()),
    );
    expect(find.byType(NebulaApp), findsOneWidget);
  });
}
