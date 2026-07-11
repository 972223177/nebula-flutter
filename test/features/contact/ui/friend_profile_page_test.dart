import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:nebula_flutter/core/services/auth/token_manager.dart';
import 'package:nebula_flutter/core/services/grpc/cancel_token.dart';
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart'
    show tokenManagerProvider;
import 'package:nebula_flutter/features/contact/data/models/friend_model.dart';
import 'package:nebula_flutter/features/contact/providers/contact_notifier.dart';
import 'package:nebula_flutter/features/contact/ui/friend_profile_page.dart';

void main() {
  const friend = FriendModel(uid: 7, username: 'alice', displayName: 'Alice');

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Widget build(FriendModel f, {_FakeContactNotifier? notifier}) {
    final router = GoRouter(
      // 资料页作为 '/' 的子路由，保证有父页可 pop（真实场景由抽屉 push 进入）。
      initialLocation: '/contacts/7',
      routes: [
        GoRoute(
          path: '/',
          builder: (_, __) => const Scaffold(body: Text('HOME')),
          routes: [
            GoRoute(
              path: 'contacts/:uid',
              builder: (_, state) => FriendProfilePage(
                uid: int.parse(state.pathParameters['uid']!),
                display: state.extra as String?,
              ),
            ),
          ],
        ),
        GoRoute(
          path: '/conversations/:conversationId',
          builder: (_, state) => Scaffold(
            body: Text('CHAT:${state.pathParameters['conversationId']}'),
          ),
        ),
      ],
    );
    return ProviderScope(
      overrides: [
        tokenManagerProvider.overrideWithValue(const _FakeTokenManager()),
        contactNotifierProvider.overrideWith(
          () => notifier ?? _FakeContactNotifier(friends: [f]),
        ),
      ],
      child: MaterialApp.router(routerConfig: router),
    );
  }

  testWidgets('好友资料页 应 渲染昵称/用户名与操作项', (tester) async {
    await tester.pumpWidget(build(friend));
    expect(find.text('Alice'), findsOneWidget);
    expect(find.text('@alice'), findsOneWidget);
    expect(find.widgetWithText(ListTile, '发消息'), findsOneWidget);
    expect(find.widgetWithText(ListTile, '删除好友'), findsOneWidget);
  });

  testWidgets('好友资料页 点击发消息 应 跳转私聊会话', (tester) async {
    await tester.pumpWidget(build(friend));
    await tester.tap(find.widgetWithText(ListTile, '发消息'));
    await tester.pumpAndSettle();
    // buildPrivateConversationId(100,7) → 较小值在前：private:7:100
    expect(find.text('CHAT:private:7:100'), findsOneWidget);
  });

  testWidgets('好友资料页 点击删除好友 应 弹确认框并调用 deleteFriend',
      (tester) async {
    final notifier = _FakeContactNotifier(friends: [friend]);
    await tester.pumpWidget(build(friend, notifier: notifier));
    await tester.tap(find.widgetWithText(ListTile, '删除好友'));
    await tester.pumpAndSettle();
    // 破坏性确认弹窗标题（与列表项标题共存）。
    expect(find.text('删除好友'), findsWidgets);
    await tester.tap(find.widgetWithText(FilledButton, '删除'));
    await tester.pumpAndSettle();
    expect(notifier.deleteCalled, isTrue);
    // 删除成功后 pop 回父页（HOME）。
    expect(find.text('HOME'), findsOneWidget);
  });
}

/// 内存态返回指定好友列表，避免真实网络/DB；deleteFriend 仅置标记。
class _FakeContactNotifier extends ContactNotifier {
  final List<FriendModel> friends;
  bool deleteCalled = false;

  _FakeContactNotifier({required this.friends});

  @override
  ContactState scopedBuild() => ContactLoaded(
        friends: friends,
        groupedFriends: {'A': friends},
      );

  @override
  Future<void> deleteFriend(int uid, {CancelToken? cancelToken}) async {
    deleteCalled = true;
  }
}

/// 仅满足 getCurrentUserId，无需 AppInit 初始化。
class _FakeTokenManager implements TokenManager {
  const _FakeTokenManager();

  @override
  int? getCurrentUserId() => 100;

  @override
  String? getToken() => null;

  @override
  bool hasToken() => true;

  @override
  bool isTokenExpired() => false;

  @override
  Future<void> saveToken(String token) async {}

  @override
  Future<void> saveUserId(int userId) async {}

  @override
  Future<void> clearToken() async {}
}
