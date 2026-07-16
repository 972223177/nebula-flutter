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

  Widget build(FriendModel f, {ContactNotifier? notifier}) {
    final router = GoRouter(
      // 资料页作为 '/' 的子路由，保证有父页可 pop（真实场景由抽屉 push 进入）。
      initialLocation: '/contacts/7',
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: Text('HOME')),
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

  testWidgets('好友资料页 点击删除好友 应 弹确认框并调用 deleteFriend', (tester) async {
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

  testWidgets('好友资料页 删除好友失败 应 显示错误并可重试直至成功', (tester) async {
    final notifier = _FlakyContactNotifier(friends: [friend]);
    await tester.pumpWidget(build(friend, notifier: notifier));
    await tester.tap(find.widgetWithText(ListTile, '删除好友'));
    await tester.pumpAndSettle();
    // 首次确认 → onConfirm 抛异常 → 错误态 + 重试按钮，弹窗未关闭。
    await tester.tap(find.widgetWithText(FilledButton, '删除'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(FilledButton, '重试'), findsOneWidget);
    expect(find.textContaining('network error'), findsOneWidget);
    expect(find.text('HOME'), findsNothing);
    // 重试 → 第二次成功 → 弹窗关闭并 pop 回父页。
    await tester.tap(find.widgetWithText(FilledButton, '重试'));
    await tester.pumpAndSettle();
    expect(find.text('HOME'), findsOneWidget);
    expect(notifier.deleteCalls, 2);
  });

  testWidgets('好友资料页 点击删除好友后取消 应 留在本页且不调用 deleteFriend', (tester) async {
    final notifier = _FakeContactNotifier(friends: [friend]);
    await tester.pumpWidget(build(friend, notifier: notifier));
    await tester.tap(find.widgetWithText(ListTile, '删除好友'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, '取消'));
    await tester.pumpAndSettle();
    expect(notifier.deleteCalled, isFalse);
    // 仍在资料页（显示好友名），未回 HOME。
    expect(find.text('Alice'), findsOneWidget);
    expect(find.text('HOME'), findsNothing);
  });

  testWidgets('好友资料页 删除后好友被移除 应 缓存昵称不闪烁为 Unknown',
      (tester) async {
    final notifier = _RemovingContactNotifier(friends: [friend]);
    await tester.pumpWidget(build(friend, notifier: notifier));
    expect(find.text('Alice'), findsOneWidget);

    await tester.tap(find.widgetWithText(ListTile, '删除好友'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '删除'));
    // deleteFriend 将好友从列表移除并推新 state（模拟 Drift Stream 推空），
    // 本页背后重渲染：好友变 null，缓存应兜底显示删除前的 'Alice' 而非 'Unknown'。
    await tester.pump();
    final nameFinder = find.byKey(const Key('friend_name'));
    if (nameFinder.evaluate().isNotEmpty) {
      expect(tester.widget<Text>(nameFinder).data, isNot('Unknown'));
      expect(tester.widget<Text>(nameFinder).data, 'Alice');
    }
    await tester.pumpAndSettle();
    // 删除成功后 pop 回父页（HOME）。
    expect(find.text('HOME'), findsOneWidget);
  });

  testWidgets('好友资料页 在好友未加载时 应 回退显示 Unknown 且不崩溃', (tester) async {
    await tester.pumpWidget(build(friend, notifier: _LoadingContactNotifier()));
    expect(find.text('Unknown'), findsOneWidget);
    expect(find.widgetWithText(ListTile, '发消息'), findsOneWidget);
    expect(find.widgetWithText(ListTile, '删除好友'), findsOneWidget);
  });
}

/// 删除好友时把好友从列表移除并推新 state（模拟 Drift Stream 推空），
/// 用于校验本页在 friend 变 null 后是否闪烁为 'Unknown'。
class _RemovingContactNotifier extends ContactNotifier {
  final List<FriendModel> friends;

  _RemovingContactNotifier({required this.friends});

  @override
  ContactState scopedBuild() => ContactLoaded(
        friends: friends,
        groupedFriends: {'A': friends},
      );

  @override
  Future<void> deleteFriend(int uid, {ReadOnlyCancelToken? cancelToken}) async {
    // 删除写库后 Stream 推空：好友从列表移除，触发资料页重渲染。
    state = const ContactLoaded(
      friends: [],
      groupedFriends: {},
    );
  }
}

/// 内存态返回指定好友列表，避免真实网络/DB；deleteFriend 仅置标记。
class _FakeContactNotifier extends ContactNotifier {
  final List<FriendModel> friends;
  bool deleteCalled = false;

  _FakeContactNotifier({required this.friends});

  @override
  ContactState scopedBuild() =>
      ContactLoaded(friends: friends, groupedFriends: {'A': friends});

  @override
  Future<void> deleteFriend(int uid, {ReadOnlyCancelToken? cancelToken}) async {
    deleteCalled = true;
  }
}

/// 首次 deleteFriend 抛异常（模拟网络错误），第二次成功，用于校验重试逻辑。
class _FlakyContactNotifier extends ContactNotifier {
  final List<FriendModel> friends;
  int deleteCalls = 0;

  _FlakyContactNotifier({required this.friends});

  @override
  ContactState scopedBuild() =>
      ContactLoaded(friends: friends, groupedFriends: {'A': friends});

  @override
  Future<void> deleteFriend(int uid, {ReadOnlyCancelToken? cancelToken}) async {
    deleteCalls++;
    if (deleteCalls == 1) {
      throw Exception('network error');
    }
  }
}

/// 返回非 ContactLoaded 态，校验资料页回退渲染不崩溃。
class _LoadingContactNotifier extends ContactNotifier {
  @override
  ContactState scopedBuild() => const ContactLoading();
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
