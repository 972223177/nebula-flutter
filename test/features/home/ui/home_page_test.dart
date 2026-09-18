import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:nebula_flutter/core/theme/app_theme.dart';

import 'package:nebula_flutter/features/ai_assistant/data/models/ai_chat_state.dart';
import 'package:nebula_flutter/features/ai_assistant/data/models/assistant_session_model.dart';
import 'package:nebula_flutter/features/ai_assistant/providers/ai_assistant_notifier.dart';
import 'package:nebula_flutter/features/ai_assistant/ui/widgets/ai_assistant_center_tab_button.dart';
import 'package:nebula_flutter/features/contact/providers/contact_notifier.dart';
import 'package:nebula_flutter/features/home/ui/home_page.dart';

/// 仅用于测试：返回空联系人列表，避免真实 [ContactNotifier] 走 gRPC / 本地库。
class _FakeContactNotifier extends ContactNotifier {
  @override
  ContactState build() => const ContactLoaded(friends: [], groupedFriends: {});
}

/// 仅用于测试：AI 助手 tab 的 AppBar action 会读该 provider，
/// 用空消息的 AiReady 避免真实 notifier 走 DB / 模型初始化。
class _FakeAiNotifier extends AIAssistantNotifier {
  @override
  AiChatState build() => const AiReady(
        sessionId: 's1',
        messages: [],
        character: AssistantPersona(
          id: 'builtin_default',
          userId: '0',
          name: '默认',
          avatarEmoji: '🤖',
          createdAt: 0,
        ),
      );
}

/// 用真实 [HomePage] 搭一个最小 GoRouter：StatefulShellRoute 自动提供
/// [StatefulNavigationShell]，branch 页用可辨识 stub 文本（空 widget 无法
/// 断言分支切换），避免引入额外 Scaffold。
GoRouter _buildRouter() => GoRouter(
      initialLocation: '/conversations',
      routes: [
        StatefulShellRoute.indexedStack(
          builder: (_, _, shell) => HomePage(navigationShell: shell),
          branches: [
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: '/conversations',
                  builder: (_, _) => const Text('CONV_BRANCH_STUB'),
                ),
              ],
            ),
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: '/ai-assistant',
                  builder: (_, _) => const Text('AI_BRANCH_STUB'),
                ),
              ],
            ),
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: '/profile',
                  builder: (_, _) => const Text('PROFILE_BRANCH_STUB'),
                ),
              ],
            ),
          ],
        ),
      ],
    );

void main() {
  testWidgets(
      '首页菜单按钮点击应打开联系人抽屉且不抛 Scaffold.of 异常',
      (tester) async {
    final router = _buildRouter();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          contactNotifierProvider.overrideWith(() => _FakeContactNotifier()),
        ],
        child: MaterialApp.router(theme: AppTheme.dark, routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    // 仅 HomePage 提供 Scaffold，取其状态。
    final scaffold =
        tester.state<ScaffoldState>(find.byType(Scaffold).first);
    expect(scaffold.isDrawerOpen, isFalse,
        reason: '初始抽屉应处于关闭态');

    // 点击菜单按钮。此前此处会因 Scaffold.of(context) 使用 HomePage 自身
    // context（在 Scaffold 之上）抛 FlutterError，导致打开抽屉失败。
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();

    // 抽屉应已打开（打开失败会让本用例在上方 tap 处抛错而失败）。
    expect(scaffold.isDrawerOpen, isTrue,
        reason: '点击菜单后抽屉应打开');

    // 抽屉面板内容应可见（联系人标题）。
    expect(find.text('联系人'), findsWidgets);
  });

  testWidgets('底部导航应为 3 tab（消息 | AI 助手 | 我的），点击 AI 切到中间分支',
      (tester) async {
    final router = _buildRouter();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          contactNotifierProvider.overrideWith(() => _FakeContactNotifier()),
          aiAssistantNotifierProvider.overrideWith(() => _FakeAiNotifier()),
        ],
        child: MaterialApp.router(theme: AppTheme.dark, routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    // 结构：3 个 destination，AI 助手居中
    expect(find.byType(NavigationDestination), findsNWidgets(3));
    expect(find.text('消息'), findsOneWidget);
    expect(find.text('AI 助手'), findsOneWidget);
    expect(find.text('我的'), findsOneWidget);

    // 初始在消息分支（AI 分支 offstage）
    expect(find.text('CONV_BRANCH_STUB'), findsOneWidget);
    expect(find.text('AI_BRANCH_STUB'), findsNothing);

    // 中间槽为 AI 浮起圆钮（突出化样式），label 仍保留在圆钮下方
    expect(find.byType(AiAssistantCenterTabButton), findsOneWidget,
        reason: '底部导航中间槽应为 AI 助手浮起圆钮');

    // 点击中心圆钮 → goBranch(1)，切到中间分支
    await tester.tap(find.byType(AiAssistantCenterTabButton));
    await tester.pumpAndSettle();

    expect(find.text('AI_BRANCH_STUB'), findsOneWidget,
        reason: '点击 AI 助手应切换到中间分支');
    expect(find.text('CONV_BRANCH_STUB'), findsNothing,
        reason: '原分支应 offstage');
    // AI 分支 AppBar：标题来自 HomePage 按分支定制
    expect(find.text('Nebula 助手'), findsOneWidget);
  });

  testWidgets('根路由系统返回应被 PopScope 拦截、不退出（二次返回才退出）',
      (tester) async {
    // mock SystemNavigator.pop，验证根路由返回是否被消费（不真正退出）。
    const systemChannel =
        MethodChannel('flutter/platform', JSONMethodCodec());
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    String? lastSystemPop;
    messenger.setMockMethodCallHandler(systemChannel, (call) async {
      if (call.method == 'SystemNavigator.pop') lastSystemPop = 'invoked';
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(systemChannel, null));

    final router = _buildRouter();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          contactNotifierProvider.overrideWith(() => _FakeContactNotifier()),
        ],
        child: MaterialApp.router(theme: AppTheme.dark, routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    // 首次系统返回：PopScope(canPop:false) 接管 → 提示，不应退出。
    final didPop1 = await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(didPop1, isTrue, reason: '首次返回应被 PopScope 消费');
    expect(lastSystemPop, isNull, reason: '首次返回不应真正退出');

    // 窗口期内再次返回：二次返回守卫触发真正退出。
    final didPop2 = await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(didPop2, isTrue);
    expect(lastSystemPop, equals('invoked'),
        reason: '根路由二次返回应真正退出');
  });

  testWidgets('抽屉展开时系统返回应关闭抽屉、不触发退出守卫',
      (tester) async {
    // mock SystemNavigator.pop，验证返回是否被消费（不真正退出）。
    const systemChannel =
        MethodChannel('flutter/platform', JSONMethodCodec());
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    String? lastSystemPop;
    messenger.setMockMethodCallHandler(systemChannel, (call) async {
      if (call.method == 'SystemNavigator.pop') lastSystemPop = 'invoked';
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(systemChannel, null));

    final router = _buildRouter();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          contactNotifierProvider.overrideWith(() => _FakeContactNotifier()),
        ],
        child: MaterialApp.router(theme: AppTheme.dark, routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    final scaffold =
        tester.state<ScaffoldState>(find.byType(Scaffold).first);

    // 打开抽屉。
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    expect(scaffold.isDrawerOpen, isTrue, reason: '点击菜单后抽屉应打开');

    // 抽屉展开时按返回：应由框架原生关闭抽屉（[LocalHistoryEntry]），
    // 而非被 PopScope 拦截触发退出守卫。
    final didPop = await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(didPop, isTrue, reason: '返回应被消费（关闭抽屉）');
    expect(scaffold.isDrawerOpen, isFalse,
        reason: '抽屉展开时返回应关闭抽屉，而非卡住');
    expect(lastSystemPop, isNull,
        reason: '关闭抽屉的返回不应触发应用退出');
  });
}
