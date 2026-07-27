import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/theme/app_theme.dart';
import 'package:nebula_flutter/features/auth/providers/login_view_model.dart';
import 'package:nebula_flutter/features/auth/ui/login_page.dart';

class _FakeLoginNotifier extends LoginNotifier {
  @override
  LoginPageState scopedBuild() => const LoginPageIdle();
}

class _FakeLoadingLoginNotifier extends LoginNotifier {
  @override
  LoginPageState scopedBuild() => const LoginPageLoading();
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
          child: MaterialApp(theme: AppTheme.dark, home: const LoginPage()),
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
          child: MaterialApp(theme: AppTheme.dark, home: const LoginPage()),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Nebula Chat'), findsOneWidget);
    });
  });

  group('登录页 Loading 视觉（暗色极光可见性回归测试）', () {
    // 背景：M3 dark mode 下，ColorScheme.fromSeed(#5B5BD6) 派生出的
    //   primary   = 0xffc1c1ff (L=0.567, 亮紫)
    //   onPrimary = 0xff2a2a60 (L=0.030, 深紫)
    //   surface   = 0xff131318 (L=0.007, 近黑)
    // 之前按钮在 isLoading 时 `onPressed: null` 触发 M3 disabled 配色
    // （背景 ≈ onSurface@12% 叠在 surface 上接近全黑），而 spinner 用
    // onPrimary（L=0.030）渲染其上 → 几乎不可见（深紫 on 近黑）。
    // 修复后 isLoading 时按钮保持 active 视觉，背景 = primary 亮紫，
    // spinner 用 onPrimary 在其上 = 高对比度（深紫 on 亮紫）。

    testWidgets('暗色模式 loading 时 应 渲染 spinner 颜色 = onPrimary',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            loginViewModelProvider
                .overrideWith(() => _FakeLoadingLoginNotifier()),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            darkTheme: AppTheme.dark,
            themeMode: ThemeMode.dark,
            home: const LoginPage(),
          ),
        ),
      );
      // CircularProgressIndicator 是无限动画，pumpAndSettle 会超时；这里只需
      // 推进足够帧让 widget 树稳定、Entrance 等入场动画走完即可。
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      // 验证 LoginPage 内渲染了 CircularProgressIndicator（之前会被 Tooltip
      // 包裹的 FilledButton 内部的 spinner 仍应在树中）。
      final progressFinder = find.descendant(
        of: find.byType(FilledButton),
        matching: find.byType(CircularProgressIndicator),
      );
      expect(progressFinder, findsOneWidget,
          reason: 'loading 状态下 FilledButton 内应渲染一个 spinner');

      // 验证 spinner 颜色 = scheme.onPrimary（深紫），确保在 dark mode
      // primary 亮紫背景上是高对比度。
      final progress = tester.widget<CircularProgressIndicator>(progressFinder);
      final scheme = Theme.of(tester.element(find.byType(LoginPage)))
          .colorScheme;
      expect(progress.color, equals(scheme.onPrimary),
          reason: 'loading 颜色应取 onPrimary（深紫），在 primary 亮紫背景上高对比度');
    });

    testWidgets('暗色模式 loading + 已勾选协议 应 按钮 onPressed 非空（保持 active）',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            loginViewModelProvider
                .overrideWith(() => _FakeLoadingLoginNotifier()),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            darkTheme: AppTheme.dark,
            themeMode: ThemeMode.dark,
            home: const LoginPage(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      // 模拟用户勾选协议（点击 AgreementCheckbox 内部的 Checkbox）。
      await tester.tap(find.byType(Checkbox));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      // 关键断言：isLoading 状态下 FilledButton.onPressed **不为 null**。
      // 防重入由 LoginNotifier 内部 `if (state is LoginPageLoading) return;`
      // 保障（详见 login_page 注释）。
      final loginButton = tester.widget<FilledButton>(
        find.byType(FilledButton),
      );
      expect(loginButton.onPressed, isNotNull,
          reason: 'loading 状态下按钮应保持 active（onPressed 不为 null），'
              '避免 onPrimary spinner 在 disabled 暗灰背景上"消失"');

      // 同时确认 button 内渲染的是 spinner 而不是 "登录" 文字。
      expect(find.descendant(
        of: find.byType(FilledButton),
        matching: find.byType(CircularProgressIndicator),
      ), findsOneWidget);
      expect(find.descendant(
        of: find.byType(FilledButton),
        matching: find.text('登录'),
      ), findsNothing);
    });

    testWidgets('暗色模式 idle + 未勾选协议 应 点击提交弹出同意协议弹窗并可勾选后继续',
        (tester) async {
      // 行为：未勾选协议时按钮保持可点击，点击后弹出「同意协议」确认弹窗，
      // 点「同意并继续」即自动勾选协议（不再静默禁用 + 仅长按 Tooltip 提示）。
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            loginViewModelProvider.overrideWith(() => _FakeLoginNotifier()),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            darkTheme: AppTheme.dark,
            themeMode: ThemeMode.dark,
            home: const LoginPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 填好合法表单（否则 validate 会先拦截，不弹协议弹窗）。
      await tester.enterText(find.byType(TextFormField).at(0), 'validuser');
      await tester.enterText(find.byType(TextFormField).at(1), 'secret1');
      await tester.pumpAndSettle();

      // 按钮可点击（不再禁用）。
      final loginButton = tester.widget<FilledButton>(
        find.byType(FilledButton),
      );
      expect(loginButton.onPressed, isNotNull,
          reason: '未勾选协议时按钮也应可点击，由弹窗引导同意');
      expect(find.text('登录'), findsOneWidget);

      // 点击提交 → 弹出协议确认弹窗（标题为「同意用户协议与隐私政策」）。
      await tester.tap(find.widgetWithText(FilledButton, '登录'));
      await tester.pumpAndSettle();
      expect(find.text('同意用户协议与隐私政策'), findsOneWidget);

      // 点「同意并继续」→ 弹窗关闭且协议被自动勾选。
      await tester.tap(find.text('同意并继续'));
      await tester.pumpAndSettle();
      expect(find.text('同意用户协议与隐私政策'), findsNothing,
          reason: '点击同意并继续后弹窗应关闭');
      expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isTrue,
          reason: '同意并继续后应自动勾选协议');
    });

    testWidgets('暗色模式 idle + 未勾选协议 应 弹窗点取消不勾选、不提交',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            loginViewModelProvider.overrideWith(() => _FakeLoginNotifier()),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            darkTheme: AppTheme.dark,
            themeMode: ThemeMode.dark,
            home: const LoginPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 填好合法表单，确保 validate 通过、能触发协议弹窗。
      await tester.enterText(find.byType(TextFormField).at(0), 'validuser');
      await tester.enterText(find.byType(TextFormField).at(1), 'secret1');
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(FilledButton, '登录'));
      await tester.pumpAndSettle();
      expect(find.text('同意用户协议与隐私政策'), findsOneWidget);

      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(find.text('同意用户协议与隐私政策'), findsNothing,
          reason: '取消后弹窗应关闭');
      expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isFalse,
          reason: '取消后协议不应被勾选');
    });
  });

  group('登录页表单校验（onUserInteraction 错误及时清除回归）', () {
    testWidgets('第一次输入非法、改回合法 应 错误提示在改正后自动消失（无需再次提交）',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            loginViewModelProvider.overrideWith(() => _FakeLoginNotifier()),
          ],
          child: MaterialApp(theme: AppTheme.dark, home: const LoginPage()),
        ),
      );
      await tester.pumpAndSettle();

      final usernameField = find.byType(TextFormField).at(0);

      // 第一次输入非法（长度 < 3）。
      await tester.enterText(usernameField, 'ab');
      await tester.pumpAndSettle();
      expect(find.text('用户名长度需为 3-32 位'), findsOneWidget,
          reason: '非法输入应显示错误');

      // 改正为合法值，未提交。
      await tester.enterText(usernameField, 'validuser');
      await tester.pumpAndSettle();
      expect(find.text('用户名长度需为 3-32 位'), findsNothing,
          reason: '输入改正为合法后错误提示应自动清除，无需再次提交');
    });
  });
}
