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

  group('注册页协议确认弹窗（与登录页对称）', () {
    testWidgets('未勾选协议 应 点击提交弹出同意协议弹窗，同意并继续后勾选协议',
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

      // 填好合法表单（否则 validate 会先拦截，不弹协议弹窗）。
      await tester.enterText(find.byType(TextFormField).at(0), 'validuser');
      await tester.enterText(find.byType(TextFormField).at(1), 'nick');
      await tester.enterText(find.byType(TextFormField).at(2), 'secret1');
      await tester.enterText(find.byType(TextFormField).at(3), 'secret1');
      await tester.pumpAndSettle();

      // 按钮可点击（不再禁用）。
      expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
          isNotNull,
          reason: '未勾选协议时按钮也应可点击，由弹窗引导同意');

      // 点击提交 → 弹出协议确认弹窗（标题为「同意用户协议与隐私政策」）。
      await tester.tap(find.widgetWithText(FilledButton, '注册'));
      await tester.pumpAndSettle();
      expect(find.text('同意用户协议与隐私政策'), findsOneWidget);

      // 点「同意并继续」→ 弹窗关闭且协议被自动勾选。
      await tester.tap(find.text('同意并继续'));
      await tester.pumpAndSettle();
      expect(find.text('同意用户协议与隐私政策'), findsNothing);
      expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isTrue,
          reason: '同意并继续后应自动勾选协议');
    });

    testWidgets('未勾选协议 应 弹窗点取消不勾选、不提交', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            registerViewModelProvider.overrideWith(() => _FakeRegisterNotifier()),
          ],
          child: const MaterialApp(home: RegisterPage()),
        ),
      );
      await tester.pumpAndSettle();

      // 填好合法表单，确保 validate 通过、能触发协议弹窗。
      await tester.enterText(find.byType(TextFormField).at(0), 'validuser');
      await tester.enterText(find.byType(TextFormField).at(1), 'nick');
      await tester.enterText(find.byType(TextFormField).at(2), 'secret1');
      await tester.enterText(find.byType(TextFormField).at(3), 'secret1');
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(FilledButton, '注册'));
      await tester.pumpAndSettle();
      expect(find.text('同意用户协议与隐私政策'), findsOneWidget);

      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(find.text('同意用户协议与隐私政策'), findsNothing);
      expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isFalse,
          reason: '取消后协议不应被勾选');
    });
  });
}
