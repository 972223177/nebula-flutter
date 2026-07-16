import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:nebula_flutter/features/contact/data/models/friend_model.dart';
import 'package:nebula_flutter/features/contact/providers/contact_list_view_model.dart';
import 'package:nebula_flutter/features/contact/ui/contacts_drawer.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  /// 以 [Scaffold.drawer] 承载 [ContactsDrawerPage]，并提供打开按钮与
  /// /contacts/:uid 目标路由，用于验证抽屉的打开/跳转/返回关闭行为。
  GoRouter buildRouter() => GoRouter(
        initialLocation: '/',
        routes: [
          GoRoute(
            path: '/',
            // ignore: unnecessary_underscores
            builder: (_, __) => Scaffold(
              drawer: const ContactsDrawerPage(),
              body: Builder(
                builder: (context) => Center(
                  child: FilledButton(
                    onPressed: () => Scaffold.of(context).openDrawer(),
                    child: const Text('OPEN'),
                  ),
                ),
              ),
            ),
          ),
          GoRoute(
            path: '/contacts/:uid',
            builder: (_, state) => Text('PROFILE:${state.pathParameters['uid']}'),
          ),
        ],
      );

  testWidgets('联系人抽屉 打开 应 显示好友且上一页保留在背后', (tester) async {
    final router = buildRouter();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [contactListPageViewModelProvider.overrideWith(() => _FakeContactListVm())],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    // 经 Scaffold.drawer 打开：半透明遮罩 + 上一页保留在背后可见。
    await tester.tap(find.text('OPEN'));
    await tester.pumpAndSettle();

    expect(find.byType(Drawer), findsOneWidget, reason: '应打开抽屉');
    expect(find.text('Bob'), findsOneWidget, reason: '抽屉应显示好友');
  });

  testWidgets('联系人抽屉 点击好友 应 跳转好友资料页并关闭抽屉', (tester) async {
    final router = buildRouter();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [contactListPageViewModelProvider.overrideWith(() => _FakeContactListVm())],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('OPEN'));
    await tester.pumpAndSettle();
    expect(find.byType(Drawer), findsOneWidget, reason: '抽屉应已打开');

    // 抽屉内点击好友 Bob (uid=5) → 关闭抽屉并跳转 /contacts/5。
    await tester.tap(find.text('Bob'));
    await tester.pumpAndSettle();

    expect(find.text('PROFILE:5'), findsOneWidget, reason: '应跳转到好友资料页');
    expect(find.byType(Drawer), findsNothing, reason: '抽屉应已关闭');
  });

  testWidgets('联系人抽屉 系统返回键 应 关闭抽屉且不退出', (tester) async {
    final router = buildRouter();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [contactListPageViewModelProvider.overrideWith(() => _FakeContactListVm())],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('OPEN'));
    await tester.pumpAndSettle();
    expect(find.byType(Drawer), findsOneWidget, reason: '抽屉应已打开');

    // 系统返回键（经 DrawerController → 框架 pop 抽屉路由）。
    final didPop = await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(didPop, isTrue);
    expect(find.byType(Drawer), findsNothing, reason: '抽屉应被返回键关闭');
  });
}

class _FakeContactListVm extends ContactListPageNotifier {
  @override
  ContactListPageState scopedBuild() => const ContactListPageReady(
        friends: [FriendModel(uid: 5, displayName: 'Bob')],
        groupedFriends: {
          'B': [FriendModel(uid: 5, displayName: 'Bob')],
        },
        hasUnreadRequests: false,
      );
}
