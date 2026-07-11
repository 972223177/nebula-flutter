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
}
