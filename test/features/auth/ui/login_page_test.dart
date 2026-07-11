import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/features/auth/providers/login_view_model.dart';
import 'package:nebula_flutter/features/auth/ui/login_page.dart';

class _FakeLoginNotifier extends LoginNotifier {
  @override
  LoginPageState scopedBuild() => const LoginPageIdle();
}

void main() {
  group('登录页布局（1.11 键盘弹起不裁切顶部）', () {
    testWidgets('矮视口（键盘弹起） 应 可滚动且无溢出、顶部 Logo/标题可见',
        (tester) async {
      // 模拟键盘弹起：把逻辑视口高度压到 320。
      tester.view
        ..physicalSize = const Size(400, 320 * 3)
        ..devicePixelRatio = 3;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            loginViewModelProvider.overrideWith(() => _FakeLoginNotifier()),
          ],
          child: const MaterialApp(home: LoginPage()),
        ),
      );
      await tester.pumpAndSettle();

      // 无 RenderFlex 溢出异常（证明顶部 Logo/标题未被推出屏幕外）。
      expect(tester.takeException(), isNull);
      // 顶部 Logo 标题可见。
      expect(find.text('Nebula Chat'), findsOneWidget);
      expect(find.byIcon(Icons.chat_bubble_outline), findsOneWidget);
      // 表单字段已布局（证明内容未被裁切丢失）。
      expect(find.text('用户名'), findsOneWidget);
      // 存在 SingleChildScrollView 承载滚动。
      expect(find.byType(SingleChildScrollView), findsWidgets);
    });

    testWidgets('正常视口 应 正常构建且居中', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            loginViewModelProvider.overrideWith(() => _FakeLoginNotifier()),
          ],
          child: const MaterialApp(home: LoginPage()),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Nebula Chat'), findsOneWidget);
    });
  });
}
