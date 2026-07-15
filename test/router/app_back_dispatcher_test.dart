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
/// 核心断言：自定义 dispatcher 只负责「全局 Loading 遮罩优先消费」，
/// 其余（二级 GoRoute 出栈 / Dialog / BottomSheet / Drawer 关闭 / 根路由双击退出）
/// 全部交由 go_router 原生返回链路（[super.didPopRoute]）。断言重点验证：
/// 任何「有内容可 pop」的场景都**绝不触发 SystemNavigator.pop 退到桌面**，
/// 只有根路由双击才真正退出。
void main() {
  // SystemNavigator.pop 在测试环境会触发 native 通道，需要 mock 防止泄漏。
  // SystemChannels.platform 使用 JSONMethodCodec,不是默认的 StandardMethodCodec。
  TestWidgetsFlutterBinding.ensureInitialized();
  const systemChannel = MethodChannel('flutter/platform', JSONMethodCodec());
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

  /// 与 [mountApp] 同构，但允许传入自定义路由表（如 StatefulShellRoute / Drawer）。
  Future<(ProviderContainer, LoadingBarrierBackDispatcher, GoRouter)> pumpApp(
    WidgetTester tester,
    GlobalKey<NavigatorState> navKey,
    GoRouter router,
  ) async {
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
    return (container, dispatcher, router);
  }

  /// 构造简化 GoRouter + 自定义 backButtonDispatcher，模拟生产环境
  /// （routeInformation* + routerDelegate + backButtonDispatcher，不用 routerConfig，
  /// 因二者互斥）。
  /// `useSub` 为 true 时加 /sub 路由,模拟二级页面。
  Future<(ProviderContainer, LoadingBarrierBackDispatcher, GoRouter)>
      mountApp(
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
    return pumpApp(tester, navKey, router);
  }

  group('LoadingBarrierBackDispatcher.didPopRoute', () {
    // ── 根路由 + 无弹窗：首次提示、二次退出 ──

    testWidgets('根路由 + 无弹窗 → 首次返回键消费(提示) 且不退出', (tester) async {
      final (container, dispatcher, _) = await mountApp(tester);

      final handled = await dispatcher.didPopRoute();

      expect(handled, isTrue, reason: '首次返回键应被消费(显示退出提示)');
      expect(lastSystemPop, isNull, reason: '首次不应真正退出 app');
      container.dispose();
    });

    testWidgets('根路由 + 二次返回 → 第二次 SystemNavigator.pop 真正退出',
        (tester) async {
      final (container, dispatcher, _) = await mountApp(tester);

      await dispatcher.didPopRoute(); // 首次 → 提示
      await dispatcher.didPopRoute(); // 二次 → 真正退出

      expect(lastSystemPop, equals('invoked'));
      container.dispose();
    });

    // ── 二级页面 + 无弹窗(关键回归)──

    testWidgets(
        '★ 二级页面 + 无弹窗 → didPopRoute 消费(由 go_router pop 子路由) 且不退出',
        (tester) async {
      // 历史回归:Android 16 上 dispatcher 曾因单用 canPop 看不全嵌套
      // GoRoute,导致二级页面按返回键直接退到桌面。现交由 go_router 原生
      // _findCurrentNavigator().maybePop() 处理。
      final (container, dispatcher, router) =
          await mountApp(tester, useSub: true);

      router.push('/sub');
      await tester.pumpAndSettle();
      expect(find.text('sub-page'), findsOneWidget);

      final handled = await dispatcher.didPopRoute();
      await tester.pumpAndSettle();

      expect(handled, isTrue, reason: 'go_router 应消费并返回 true');
      expect(lastSystemPop, isNull, reason: '二级页面按返回键绝不应退出 app');
      expect(find.text('sub-page'), findsNothing, reason: '子路由应被 pop');
      expect(find.text('root-page'), findsOneWidget, reason: '应回到根路由');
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
      final (container, dispatcher, _) = await pumpApp(tester, navKey, router);

      expect(find.text('conv-list'), findsOneWidget);

      router.push('/contacts/add');
      await tester.pumpAndSettle();
      expect(find.text('add-friend'), findsOneWidget);

      // 模拟 Android 系统返回键
      final didPop = await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(didPop, isTrue);
      expect(find.text('add-friend'), findsNothing,
          reason: 'AddFriendPage 应在系统返回键后被 pop');
      expect(find.text('conv-list'), findsOneWidget,
          reason: '应回到 ConversationListPage,而不是退到桌面');
      expect(lastSystemPop, isNull, reason: '绝不应退出 app');
      container.dispose();
    });

    // ── 弹窗 / BottomSheet ──

    testWidgets('弹窗(Dialog)在二级页面打开 → didPopRoute 消费(关弹窗) 且不退出',
        (tester) async {
      final (container, dispatcher, router) =
          await mountApp(tester, useSub: true);

      router.push('/sub');
      await tester.pumpAndSettle();
      expect(find.text('sub-page'), findsOneWidget);

      await tester.tap(find.text('open-dialog'));
      await tester.pumpAndSettle();
      expect(find.text('dialog-content'), findsOneWidget);

      final handled = await dispatcher.didPopRoute();
      await tester.pumpAndSettle();

      expect(handled, isTrue, reason: 'go_router 应消费(关闭 Dialog)');
      expect(lastSystemPop, isNull);
      expect(find.text('dialog-content'), findsNothing, reason: 'Dialog 应被关闭');
      container.dispose();
    });

    testWidgets('根路由 + Dialog 弹起 → didPopRoute 消费(关弹窗) 且不退出',
        (tester) async {
      final (container, dispatcher, _) = await mountApp(tester);

      await tester.tap(find.text('open-dialog'));
      await tester.pumpAndSettle();
      expect(find.text('dialog-content'), findsOneWidget);

      final handled = await dispatcher.didPopRoute();
      await tester.pumpAndSettle();

      expect(handled, isTrue, reason: 'go_router 应消费(关闭 Dialog)');
      expect(lastSystemPop, isNull);
      expect(find.text('dialog-content'), findsNothing);
      container.dispose();
    });

    testWidgets('根路由 + Dialog 弹起 → 模拟系统返回 → Dialog 关闭、不退出',
        (tester) async {
      final (container, dispatcher, _) = await mountApp(tester);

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

    testWidgets('BottomSheet(useRootNavigator:true) → didPopRoute 消费(关 sheet) 且不退出',
        (tester) async {
      final (container, dispatcher, _) = await mountApp(tester);

      await tester.tap(find.text('open-sheet'));
      await tester.pumpAndSettle();
      expect(find.text('sheet-content'), findsOneWidget);

      final handled = await dispatcher.didPopRoute();
      await tester.pumpAndSettle();

      expect(handled, isTrue, reason: 'go_router 应消费(关闭 BottomSheet)');
      expect(lastSystemPop, isNull);
      expect(find.text('sheet-content'), findsNothing);
      container.dispose();
    });

    // ── Drawer：验证 go_router 原生返回链路能关闭 Drawer ──

    testWidgets('Drawer 打开 → didPopRoute 消费(关闭 Drawer) 且不退出',
        (tester) async {
      final navKey = GlobalKey<NavigatorState>(debugLabel: 'test-root');
      final router = GoRouter(
        navigatorKey: navKey,
        initialLocation: '/',
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => const _DrawerHome(),
          ),
        ],
      );
      final (container, dispatcher, _) = await pumpApp(tester, navKey, router);
      await tester.pumpAndSettle();

      final state = tester.state<ScaffoldState>(find.byType(Scaffold));
      state.openDrawer();
      await tester.pumpAndSettle();
      expect(state.isDrawerOpen, isTrue, reason: 'Drawer 应已打开');

      final handled = await dispatcher.didPopRoute();
      await tester.pumpAndSettle();

      expect(handled, isTrue, reason: 'go_router 应消费(关闭 Drawer)');
      expect(state.isDrawerOpen, isFalse, reason: 'Drawer 应被关闭');
      expect(lastSystemPop, isNull, reason: '绝不应退出 app');
      container.dispose();
    });

    testWidgets(
        '★ Drawer 在 StatefulShellRoute 外壳(HomePage)打开 → didPopRoute 关闭 Drawer 且不退出',
        (tester) async {
      // 复现生产 HomePage 结构:Drawer 位于 StatefulShellRoute 的 **外壳**
      // builder 中(渲染在根 navigator 上),而非 branch 内。shell 持有 Drawer,
      // branch 内是普通页面。验证 go_router 17 的 _findCurrentNavigator()
      // .maybePop() 能否经根 navigator 关闭 Drawer LocalHistoryEntry。
      final navKey = GlobalKey<NavigatorState>(debugLabel: 'test-root');
      final shellKey = GlobalKey<ScaffoldState>();
      final router = GoRouter(
        navigatorKey: navKey,
        initialLocation: '/conversations',
        routes: [
          StatefulShellRoute.indexedStack(
            builder: (_, _, shell) => Scaffold(
              key: shellKey,
              drawer: const Drawer(child: Text('drawer-content')),
              body: shell,
            ),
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
        ],
      );
      final (container, dispatcher, _) = await pumpApp(tester, navKey, router);
      await tester.pumpAndSettle();

      final state = shellKey.currentState!;
      state.openDrawer();
      await tester.pumpAndSettle();
      expect(state.isDrawerOpen, isTrue, reason: 'Drawer 应已打开');

      final handled = await dispatcher.didPopRoute();
      await tester.pumpAndSettle();

      expect(handled, isTrue, reason: 'go_router 应消费(关闭 Drawer)');
      expect(state.isDrawerOpen, isFalse, reason: 'Drawer 应被关闭');
      expect(lastSystemPop, isNull, reason: '绝不应退出 app');
      container.dispose();
    });

    // ── loading 遮罩 ──

    testWidgets('loading 激活 → 返回键先关闭 loading、消费 且不退出',
        (tester) async {
      final (container, dispatcher, _) = await mountApp(tester);

      container.read(operationNotifierProvider.notifier).start('处理中');
      expect(container.read(operationNotifierProvider).isActive, isTrue);

      final handled = await dispatcher.didPopRoute();

      expect(handled, isTrue, reason: 'loading 态下消费返回键');
      expect(container.read(operationNotifierProvider).isActive, isFalse,
          reason: 'loading 应被关闭');
      expect(lastSystemPop, isNull, reason: 'loading 态下不应真正退出');
      container.dispose();
    });

    testWidgets('根路由 + 连续两次返回键(均立即)→ 第二次真正退出',
        (tester) async {
      final (container, dispatcher, _) = await mountApp(tester);

      await dispatcher.didPopRoute(); // 首次：提示
      await dispatcher.didPopRoute(); // 二次(2s 内)：真正退出

      expect(lastSystemPop, equals('invoked'));
      container.dispose();
    });
  });
}

/// 测试用占位 widget,带可触发 Dialog / BottomSheet 的按钮,避免每个
/// 测试重复 Builder + ElevatedButton 代码。
class _SimpleHome extends StatelessWidget {
  const _SimpleHome();
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Builder(builder: (ctx) {
        return Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Center(child: Text('root-page')),
            const SizedBox(height: 16),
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

/// 带 Drawer 的占位 widget,用于验证系统返回键经 go_router 原生链路关闭 Drawer。
class _DrawerHome extends StatelessWidget {
  const _DrawerHome();
  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      drawer: Drawer(child: Text('drawer-content')),
      body: Center(child: Text('root-page')),
    );
  }
}
