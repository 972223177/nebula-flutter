import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:nebula_flutter/app/app_shell.dart';

void main() {
  testWidgets('NebulaApp 构造不抛异常', (tester) async {
    // NebulaApp 内部使用 GoRouter + ref，需要 Riverpod ProviderScope。
    // main() 启动时由 ProviderContainer + UncontrolledProviderScope 提供，
    // 测试中手动创建 ProviderContainer 模拟此根作用域。
    //
    // GoRouter redirect + refreshListenable 在测试结束时不停止，
    // 触发 _verifyInvariants 断言。完整启动链由 integration_test 覆盖。
    SharedPreferences.setMockInitialValues({});
    final c = ProviderContainer();
    addTearDown(c.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(container: c, child: const NebulaApp()),
    );
    expect(find.byType(NebulaApp), findsOneWidget);
  }, skip: true);
}
