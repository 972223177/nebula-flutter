import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:nebula_flutter/features/contact/providers/contact_notifier.dart';
import 'package:nebula_flutter/features/home/ui/home_page.dart';

/// 仅用于测试：返回空联系人列表，避免真实 [ContactNotifier] 走 gRPC / 本地库。
class _FakeContactNotifier extends ContactNotifier {
  @override
  ContactState build() => const ContactLoaded(friends: [], groupedFriends: {});
}

/// 用真实 [HomePage] 搭一个最小 GoRouter：StatefulShellRoute 自动提供
/// [StatefulNavigationShell]，branch 页用空 widget 避免引入额外 Scaffold。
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
                  builder: (_, _) => const SizedBox.shrink(),
                ),
              ],
            ),
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: '/profile',
                  builder: (_, _) => const SizedBox.shrink(),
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
        child: MaterialApp.router(routerConfig: router),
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
}
