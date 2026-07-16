import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:nebula_flutter/core/widgets/operation_loading.dart';
import 'package:nebula_flutter/core/widgets/top_notification.dart';
import 'package:nebula_flutter/router/app_back_dispatcher.dart';
import 'package:nebula_flutter/router/app_router.dart';

/// LoadingBarrierBackDispatcher 的端到端测试。
///
/// 关键：所有用例都通过生产接线（[MaterialApp.router] 的 [backButtonDispatcher]
/// 指向自定义 dispatcher）触发 `tester.binding.handlePopRoute()`，即真实走
/// `LoadingBarrierBackDispatcher.invokeCallback` → 框架 `popRoute` 链路，
/// 而不是绕开 dispatcher 直调某个内部方法。
///
/// 覆盖三个核心能力：
/// 1. 抽屉 / 子页 / 弹窗 → 交给框架关闭，**不退到桌面**；
/// 2. 根路由（无任何可 pop 内容）→ 首次提示「再按一次」，窗口期内再次返回才退出；
/// 3. loading 遮罩激活 → 关闭遮罩，不退出；
/// 并隐式验证 dispatcher 上恒为 1 个回调（不抛 "Too many elements"）。
void main() {
  // SystemNavigator.pop 在测试环境会触发 native 通道，需要 mock 防止泄漏。
  // SystemChannels.platform 使用 JSONMethodCodec,不是默认的 StandardMethodCodec。
  TestWidgetsFlutterBinding.ensureInitialized();
  const systemChannel =
      MethodChannel('flutter/platform', JSONMethodCodec());
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  String? lastSystemPop;

  setUp(() {
    lastSystemPop = null;
    messenger.setMockMethodCallHandler(systemChannel, (call) async {
      if (call.method == 'SystemNavigator.pop') lastSystemPop = 'invoked';
      return null;
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(systemChannel, null);
  });

  /// 与生产一致：把 [LoadingBarrierBackDispatcher] 作为根
  /// [backButtonDispatcher] 接线给 [MaterialApp.router]。
  ///
  /// 这是暴露 2026-07 生产崩溃「Too many elements」的关键接线——[MaterialApp.router]
  /// 会自行 [addCallback] 注册路由 pop 回调，dispatcher 若再 [addCallback] 一次
  /// 就会挂 2 个回调触发崩溃。本 helper 复现该接线以回归验证。
  Future<(ProviderContainer, LoadingBarrierBackDispatcher)> mountWithDispatcher(
    WidgetTester tester, {
    bool useSub = false,
  }) async {
    final navKey = GlobalKey<NavigatorState>(debugLabel: 'test-root');
    final router = GoRouter(
      navigatorKey: navKey,
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const _SimpleHome(),
        ),
        if (useSub)
          GoRoute(path: '/sub', builder: (_, _) => const _SimpleSubPage()),
      ],
    );
    final container = ProviderContainer(overrides: [
      globalNavigatorKeyProvider.overrideWithValue(navKey),
      goRouterProvider.overrideWithValue(router),
    ]);
    final dispatcher = LoadingBarrierBackDispatcher(container: container);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          routeInformationProvider: router.routeInformationProvider,
          routeInformationParser: router.routeInformationParser,
          routerDelegate: router.routerDelegate,
          backButtonDispatcher: dispatcher,
          builder: (_, child) =>
              Stack(children: [child!, const LoadingBarrier()]),
        ),
      ),
    );
    return (container, dispatcher);
  }

  group('LoadingBarrierBackDispatcher(生产接线 backButtonDispatcher)', () {
    // ── 根路由（无弹窗 / 抽屉）──

    testWidgets('根路由 + 无弹窗 → 首次返回键消费 + 不退出', (tester) async {
      final (container, _) = await mountWithDispatcher(tester);

      final didPop = await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(didPop, isTrue, reason: '首次返回键应被消费(显示退出提示)');
      expect(lastSystemPop, isNull,
          reason: '首次返回键不应真正调用 SystemNavigator.pop');
      container.dispose();
    });

    testWidgets('根路由 + 二次返回 → 第二次真正退出', (tester) async {
      final (container, _) = await mountWithDispatcher(tester);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute(); // 窗口期内再次返回 → 真正退出
      await tester.pumpAndSettle();

      expect(lastSystemPop, equals('invoked'));
      container.dispose();
    });

    testWidgets('根路由 + 连续两次返回键(均立即)→ 第二次真正退出', (tester) async {
      final (container, _) = await mountWithDispatcher(tester);

      await tester.binding.handlePopRoute(); // 首次：提示
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute(); // 二次(2s 内)：真正退出
      await tester.pumpAndSettle();

      expect(lastSystemPop, equals('invoked'));
      container.dispose();
    });

    // ── 抽屉（2026-07 关键回归：之前直接退到桌面）──

    testWidgets('Drawer 展开 → 返回键先关抽屉,不退出', (tester) async {
      final (container, _) = await mountWithDispatcher(tester);

      // 拉开抽屉
      await tester.tap(find.text('open-drawer'));
      await tester.pumpAndSettle();
      expect(find.text('drawer-content'), findsOneWidget,
          reason: '抽屉应已展开');

      // 模拟 Android 系统返回键
      final didPop = await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(didPop, isTrue);
      expect(find.text('drawer-content'), findsNothing,
          reason: 'Drawer 应在系统返回键后被关闭(而非退到桌面)');
      expect(lastSystemPop, isNull, reason: '绝不应退出 app');
      container.dispose();
    });

    // ── 二级页面（嵌套 Navigator）──

    testWidgets('★ 二级页面 + 无弹窗 → 系统返回关闭子路由、不退桌面',
        (tester) async {
      final (container, _) = await mountWithDispatcher(tester, useSub: true);

      final router = container.read(goRouterProvider);
      router.push('/sub');
      await tester.pumpAndSettle();
      expect(find.text('sub-page'), findsOneWidget);

      final didPop = await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(didPop, isTrue);
      expect(find.text('sub-page'), findsNothing,
          reason: '子路由应在系统返回键后被 pop');
      expect(find.text('root-page'), findsOneWidget,
          reason: '应回到根路由');
      expect(lastSystemPop, isNull, reason: '绝不应触发 SystemNavigator.pop');
      container.dispose();
    });

    testWidgets(
        '★ 生产配置:Home + push 顶层 GoRoute(/contacts/add)→ 不退桌面',
        (tester) async {
      // 复现用户实测场景:
      // - Home 在 ShellRoute 内(/conversations tab)
      // - 用户从 Drawer 点"添加好友" → context.push('/contacts/add')
      // - 用户什么都没干直接按返回键 → 期望关闭 AddFriendPage 回 Home
      final navKey = GlobalKey<NavigatorState>(debugLabel: 'test-root');
      final router = GoRouter(
        navigatorKey: navKey,
        initialLocation: '/conversations',
        routes: [
          StatefulShellRoute.indexedStack(
            builder: (_, _, shell) => shell,
            branches: [
              StatefulShellBranch(
                routes: [
                  GoRoute(
                    path: '/conversations',
                    builder: (_, _) => const Scaffold(body: Text('conv-list')),
                  ),
                ],
              ),
            ],
          ),
          GoRoute(
            path: '/contacts/add',
            builder: (_, _) => const Scaffold(body: Text('add-friend')),
          ),
        ],
      );
      final container = ProviderContainer(overrides: [
        globalNavigatorKeyProvider.overrideWithValue(navKey),
        goRouterProvider.overrideWithValue(router),
      ]);
      final dispatcher = LoadingBarrierBackDispatcher(container: container);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            routeInformationProvider: router.routeInformationProvider,
            routeInformationParser: router.routeInformationParser,
            routerDelegate: router.routerDelegate,
            backButtonDispatcher: dispatcher,
            builder: (_, child) =>
                Stack(children: [child!, const LoadingBarrier()]),
          ),
        ),
      );

      expect(find.text('conv-list'), findsOneWidget);

      router.push('/contacts/add');
      await tester.pumpAndSettle();
      expect(find.text('add-friend'), findsOneWidget);

      final didPop = await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(didPop, isTrue);
      expect(find.text('add-friend'), findsNothing,
          reason: 'AddFriendPage 应在系统返回键后被 pop');
      expect(find.text('conv-list'), findsOneWidget,
          reason: '应回到 ConversationListPage,而不是退到桌面');
      expect(lastSystemPop, isNull,
          reason: '绝不应触发 SystemNavigator.pop 退到桌面');
      container.dispose();
    });

    // ── 弹窗 / BottomSheet ──

    testWidgets('弹窗(Dialog)在二级页面打开 → 返回键先关弹窗不退出',
        (tester) async {
      final (container, _) = await mountWithDispatcher(tester, useSub: true);

      final router = container.read(goRouterProvider);
      router.push('/sub');
      await tester.pumpAndSettle();
      expect(find.text('sub-page'), findsOneWidget);

      await tester.tap(find.text('open-dialog'));
      await tester.pumpAndSettle();
      expect(find.text('dialog-content'), findsOneWidget);

      final didPop = await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(didPop, isTrue);
      expect(find.text('dialog-content'), findsNothing,
          reason: 'Dialog 应在系统返回后被关闭');
      expect(find.text('sub-page'), findsOneWidget,
          reason: '子路由应仍在栈上(只关了弹窗)');
      expect(lastSystemPop, isNull);
      container.dispose();
    });

    testWidgets('根路由 + Dialog 弹起 → 系统返回 → Dialog 关闭、不退出',
        (tester) async {
      final (container, _) = await mountWithDispatcher(tester);

      await tester.tap(find.text('open-dialog'));
      await tester.pumpAndSettle();
      expect(find.text('dialog-content'), findsOneWidget);

      final didPop = await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(didPop, isTrue);
      expect(find.text('dialog-content'), findsNothing,
          reason: 'Dialog 应在系统返回键后被关闭');
      expect(lastSystemPop, isNull, reason: '绝不应退出 app');
      container.dispose();
    });

    testWidgets(
        'BottomSheet(useRootNavigator:true) → 系统返回 → 关闭、不退出',
        (tester) async {
      final (container, _) = await mountWithDispatcher(tester);

      await tester.tap(find.text('open-sheet'));
      await tester.pumpAndSettle();
      expect(find.text('sheet-content'), findsOneWidget);

      final didPop = await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(didPop, isTrue);
      expect(find.text('sheet-content'), findsNothing,
          reason: 'BottomSheet 应在系统返回后被关闭');
      expect(lastSystemPop, isNull);
      container.dispose();
    });

    // ── loading 遮罩 ──

    testWidgets('loading 激活 → 返回键先关闭 loading,不退出', (tester) async {
      final (container, _) = await mountWithDispatcher(tester);

      container.read(operationNotifierProvider.notifier).start('处理中');
      expect(container.read(operationNotifierProvider).isActive, isTrue);

      final didPop = await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(didPop, isTrue, reason: 'loading 态下消费返回键');
      expect(container.read(operationNotifierProvider).isActive, isFalse,
          reason: 'loading 应被关闭');
      expect(lastSystemPop, isNull, reason: 'loading 态下不应真正退出');
      container.dispose();
    });
  });
}

/// 测试用占位 widget,带可触发 Drawer / Dialog / BottomSheet 的按钮,避免每个
/// 测试重复 Builder + ElevatedButton 代码。
class _SimpleHome extends StatelessWidget {
  const _SimpleHome();
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // 抽屉用于验证「返回键先关抽屉、不退桌面」的 2026-07 回归。
      drawer: const Drawer(child: Center(child: Text('drawer-content'))),
      body: Builder(builder: (ctx) {
        return Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Center(child: Text('root-page')),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: () => Scaffold.of(ctx).openDrawer(),
              child: const Text('open-drawer'),
            ),
            const SizedBox(height: 8),
            ElevatedButton(
              onPressed: () => showDialog<void>(
                context: ctx,
                useRootNavigator: true,
                builder: (_) => const Dialog(child: Text('dialog-content')),
              ),
              child: const Text('open-dialog'),
            ),
            const SizedBox(height: 8),
            ElevatedButton(
              onPressed: () => showModalBottomSheet<void>(
                context: ctx,
                useRootNavigator: true,
                builder: (_) => const SizedBox(
                  height: 200,
                  child: Center(child: Text('sheet-content')),
                ),
              ),
              child: const Text('open-sheet'),
            ),
          ],
        );
      }),
    );
  }
}

/// 二级页面占位 widget,提供弹 Dialog 按钮用于复合场景测试。
class _SimpleSubPage extends StatelessWidget {
  const _SimpleSubPage();
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Builder(builder: (ctx) {
        return Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Center(child: Text('sub-page')),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: () => showDialog<void>(
                context: ctx,
                useRootNavigator: true,
                builder: (_) => const Dialog(child: Text('dialog-content')),
              ),
              child: const Text('open-dialog'),
            ),
          ],
        );
      }),
    );
  }
}
