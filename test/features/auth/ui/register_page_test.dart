import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/features/auth/providers/register_view_model.dart';
import 'package:nebula_flutter/features/auth/ui/register_page.dart';

class _FakeRegisterNotifier extends RegisterNotifier {
  @override
  RegisterPageState scopedBuild() => const RegisterPageIdle();
}

void main() {
  group('注册页布局（1.11 键盘弹起不裁切顶部）', () {
    testWidgets('矮视口（键盘弹起） 应 可滚动且无溢出、顶部标题与字段可见',
        (tester) async {
      // 模拟键盘弹起：把逻辑视口高度压到 320。
      tester.view
        ..physicalSize = const Size(400, 320 * 3)
        ..devicePixelRatio = 3;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            registerViewModelProvider
                .overrideWith(() => _FakeRegisterNotifier()),
          ],
          child: const MaterialApp(home: RegisterPage()),
        ),
      );
      await tester.pumpAndSettle();

      // 无 RenderFlex 溢出异常（证明顶部未被推出屏幕外而触发 overflow）。
      expect(tester.takeException(), isNull);
      // 顶部 AppBar 标题可见（与注册按钮的「注册」文本区分，精确匹配 AppBar 内）。
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('注册'),
        ),
        findsOneWidget,
      );
      // 表单字段已布局（证明内容未被裁切丢失）。
      expect(find.text('用户名'), findsOneWidget);
      expect(find.text('确认密码'), findsOneWidget);
      // 存在 SingleChildScrollView 承载滚动。
      expect(find.byType(SingleChildScrollView), findsWidgets);
    });

    testWidgets('正常视口 应 正常构建且居中', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            registerViewModelProvider
                .overrideWith(() => _FakeRegisterNotifier()),
          ],
          child: const MaterialApp(home: RegisterPage()),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('注册'),
        ),
        findsOneWidget,
      );
    });
  });

  group('注册页表单校验（onUserInteraction 错误及时清除回归）', () {
    testWidgets('用户名第一次输入非法、改回合法 应 错误提示在改正后自动消失（无需再次提交）',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            registerViewModelProvider.overrideWith(() => _FakeRegisterNotifier()),
          ],
          child: const MaterialApp(home: RegisterPage()),
        ),
      );
      await tester.pumpAndSettle();

      final usernameField = find.byType(TextFormField).at(0);

      await tester.enterText(usernameField, 'ab');
      await tester.pumpAndSettle();
      expect(find.text('用户名长度需为 3-32 位'), findsOneWidget,
          reason: '非法输入应显示错误');

      await tester.enterText(usernameField, 'validuser');
      await tester.pumpAndSettle();
      expect(find.text('用户名长度需为 3-32 位'), findsNothing,
          reason: '输入改正为合法后错误提示应自动清除，无需再次提交');
    });

    testWidgets('确认密码不一致、改正为一致 应 跨字段错误提示在改正后自动消失',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            registerViewModelProvider.overrideWith(() => _FakeRegisterNotifier()),
          ],
          child: const MaterialApp(home: RegisterPage()),
        ),
      );
      await tester.pumpAndSettle();

      final passwordField = find.byType(TextFormField).at(2);
      final confirmField = find.byType(TextFormField).at(3);

      await tester.enterText(passwordField, 'secret1');
      await tester.enterText(confirmField, 'secret2');
      await tester.pumpAndSettle();
      expect(find.text('两次密码不一致'), findsOneWidget,
          reason: '确认密码与密码不一致应显示错误');

      await tester.enterText(confirmField, 'secret1');
      await tester.pumpAndSettle();
      expect(find.text('两次密码不一致'), findsNothing,
          reason: '改为一致后跨字段错误提示应自动清除');
    });
  });
}
