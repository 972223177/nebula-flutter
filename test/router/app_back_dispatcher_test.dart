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
/// 重点覆盖系统返回键的处理优先级，覆盖三个关键陷阱（2026-07 二次修订）：
///
/// 1. **GoRouter 17.x 嵌套 Navigator 架构** — 单一 `goRouter.canPop()` 或
///    `rootNavigator.canPop()` 都不够，必须取并集。
/// 2. **弹窗 ModalRoute push 到 rootNavigator** — `GoRouter.canPop()` 看不见
///    (用并集版本可补)。
/// 3. **二级 GoRoute 在嵌套 Navigator** — `rootNavigator.canPop()` 看不见
///    (用并集版本可补)。
///
/// 单测同时验证三个场景：
/// - 根路由 + 无弹窗：消费 + 提示退出
/// - 二级页面 + 无弹窗：交给 Flutter 标准 pop，**不退到桌面**
/// - 任意场景 + 弹窗打开：交给 Navigator 标准 pop 关闭弹窗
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

  /// 构造简化的 GoRouter,模拟生产环境 GoRouter 嵌套 Navigator 架构。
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
    final container = ProviderContainer(overrides: [
      globalNavigatorKeyProvider.overrideWithValue(navKey),
      goRouterProvider.overrideWithValue(router),
    ]);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          routerConfig: router,
          // 与生产一致的 builder 注入 LoadingBarrier，确保 loading 分支可达。
          builder: (_, child) =>
              Stack(children: [child!, const LoadingBarrier()]),
        ),
      ),
    );
    final dispatcher = LoadingBarrierBackDispatcher(container: container);
    return (container, dispatcher, router);
  }

  group('LoadingBarrierBackDispatcher.handleBackPress', () {
    // ── 根路由 + 无弹窗 ──

    testWidgets('根路由 + 无弹窗 → 首次返回键消费 + 不退出', (tester) async {
      final (container, dispatcher, _) = await mountApp(tester);

      final consumed = await dispatcher.handleBackPress();

      expect(consumed, isTrue, reason: '首次返回键应被消费(显示退出提示)');
      expect(lastSystemPop, isNull,
          reason: '首次返回键不应真正调用 SystemNavigator.pop');
      container.dispose();
    });

    testWidgets('根路由 + 二次返回 → 第二次调用 SystemNavigator.pop 真正退出',
        (tester) async {
      final (container, dispatcher, _) = await mountApp(tester);

      await dispatcher.handleBackPress(); // 首次 → 提示
      await dispatcher.handleBackPress(); // 二次 → 真正退出

      expect(lastSystemPop, equals('invoked'));
      container.dispose();
    });

    // ── 二级页面 + 无弹窗(2026-07 关键回归)──

    testWidgets(
        '★ 二级页面 + 无弹窗 → handleBackPress 返回 false(交给 Flutter 标准 pop)',
        (tester) async {
      // 这是之前修复留下的回归：原版用 rootNavigator.canPop() 完全看不到
      // 嵌套 Navigator 里的 GoRoute，导致二级页面按返回键直接退到桌面。
      final (container, dispatcher, router) =
          await mountApp(tester, useSub: true);

      // 用 push 模拟生产环境行为;go 是 replace 不压栈,匹配栈深度永远 = 1。
      router.push('/sub');
      await tester.pumpAndSettle();
      expect(find.text('sub-page'), findsOneWidget);

      final consumed = await dispatcher.handleBackPress();

      expect(consumed, isFalse,
          reason:
              '二级页面必须不消费,让 Flutter 标准 pop 关闭子路由,Android 16 不能退到桌面');
      expect(lastSystemPop, isNull,
          reason: '二级页面按返回键绝不应触发 SystemNavigator.pop');
      container.dispose();
    });

    testWidgets('★ 二级页面 + 模拟系统返回 → 子路由关闭、不退出',
        (tester) async {
      // 端到端:验证修复后用户实际体验——二级页面按返回键真的能 pop,
      // 而不是退到桌面。
      final (container, _, router) = await mountApp(tester, useSub: true);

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
      expect(lastSystemPop, isNull,
          reason: '绝不应退出 app');
      container.dispose();
    });

    testWidgets(
        '★ 生产配置:Home + push 顶层 GoRoute(/contacts/add)→ 不退桌面',
        (tester) async {
      // 复现用户实测场景:
      // - Home 在 ShellRoute 内(/conversations tab)
      // - 用户从 Drawer 点"添加好友" → context.push('/contacts/add')
      // - 用户什么都没干直接按返回键 → 期望关闭 AddFriendPage 回 Home
      //
      // 历史回归:Android 16 上 dispatcher 曾因为:
      // 1. 单用 goRouter.canPop() 看不全嵌套 GoRoute
      // 2. 单用 rootNavigator.canPop() 看不全嵌套 Navigator 里的 Route
      // 3. showModalBottomSheet 默认 useRootNavigator=false
      // 三种情况都会导致 Android 上直接退到桌面。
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
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            routerConfig: router,
            builder: (_, child) =>
                Stack(children: [child!, const LoadingBarrier()]),
          ),
        ),
      );

      // 进入 /conversations (ShellRoute tab)
      expect(find.text('conv-list'), findsOneWidget);

      // 从 Drawer push 添加好友页(模拟生产路径:context.push('/contacts/add'))
      router.push('/contacts/add');
      await tester.pumpAndSettle();
      expect(find.text('add-friend'), findsOneWidget);

      // 模拟 Android 系统返回键:用户什么都没干直接按返回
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

    // ── 弹窗 + 任意路由 ──

    testWidgets('弹窗(Dialog)在二级页面打开 → 返回键先关弹窗不退出',
        (tester) async {
      // 二级页面 + Dialog 同时打开的复合场景,验证两个 canPop 都为 true 时
      // 不会走到退出分支;Flutter 标准 pop 流程按栈顺序先关 ModalRoute。
      final (container, dispatcher, router) =
          await mountApp(tester, useSub: true);

      router.push('/sub');
      await tester.pumpAndSettle();
      expect(find.text('sub-page'), findsOneWidget);

      // 二级页面里弹 Dialog
      await tester.tap(find.text('open-dialog'));
      await tester.pumpAndSettle();
      expect(find.text('dialog-content'), findsOneWidget);

      final consumed = await dispatcher.handleBackPress();

      expect(consumed, isFalse,
          reason: '二级页面 + 弹窗 → 必须交给 Navigator 标准 pop');
      expect(lastSystemPop, isNull);
      container.dispose();
    });

    testWidgets('根路由 + Dialog 弹起 → handleBackPress 返回 false',
        (tester) async {
      // Dialog 默认 useRootNavigator: true,push 到 rootNavigator。
      final (container, dispatcher, _) = await mountApp(tester);

      await tester.tap(find.text('open-dialog'));
      await tester.pumpAndSettle();
      expect(find.text('dialog-content'), findsOneWidget);

      final consumed = await dispatcher.handleBackPress();

      expect(consumed, isFalse,
          reason: '弹窗打开时必须不消费,让 Navigator 标准 pop 关闭弹窗');
      expect(lastSystemPop, isNull);
      container.dispose();
    });

    testWidgets('根路由 + Dialog 弹起 → 模拟系统返回 → Dialog 关闭、不退出',
        (tester) async {
      // 端到端:模拟 Android 系统返回键(handlePopRoute),验证修复后用户
      // 实际体验——弹窗真的会被关闭,而不是直接退到桌面。
      final (container, _, _) = await mountApp(tester);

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

    testWidgets('BottomSheet(useRootNavigator:true) → handleBackPress 返回 false',
        (tester) async {
      // 验证 NebulaSheet helper 加 useRootNavigator: true 后的行为:
      // sheet 推到 rootNavigator,可以被感知。
      final (container, dispatcher, _) = await mountApp(tester);

      await tester.tap(find.text('open-sheet'));
      await tester.pumpAndSettle();
      expect(find.text('sheet-content'), findsOneWidget);

      final consumed = await dispatcher.handleBackPress();

      expect(consumed, isFalse, reason: 'BottomSheet 弹起时必须不消费');
      expect(lastSystemPop, isNull);
      container.dispose();
    });

    // ── loading 遮罩 ──

    testWidgets('loading 激活 → 返回键先关闭 loading,不退出',
        (tester) async {
      final (container, dispatcher, _) = await mountApp(tester);

      container.read(operationNotifierProvider.notifier).start('处理中');
      expect(container.read(operationNotifierProvider).isActive, isTrue);

      final consumed = await dispatcher.handleBackPress();

      expect(consumed, isTrue, reason: 'loading 态下消费返回键');
      expect(container.read(operationNotifierProvider).isActive, isFalse,
          reason: 'loading 应被关闭');
      expect(lastSystemPop, isNull, reason: 'loading 态下不应真正退出');
      container.dispose();
    });

    testWidgets('根路由 + 连续两次返回键(均立即)→ 第二次真正退出',
        (tester) async {
      final (container, dispatcher, _) = await mountApp(tester);

      await dispatcher.handleBackPress(); // 首次：提示
      await dispatcher.handleBackPress(); // 二次(2s 内)：真正退出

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
