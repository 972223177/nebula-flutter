import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:nebula_flutter/features/contact/data/models/friend_model.dart';
import 'package:nebula_flutter/features/contact/providers/contact_list_view_model.dart';
import 'package:nebula_flutter/features/group/providers/create_group_view_model.dart';
import 'package:nebula_flutter/features/group/ui/create_group_page.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Widget buildApp({
    required ContactListPageNotifier contactNotifier,
    required CreateGroupPageNotifier createNotifier,
  }) {
    final router = GoRouter(
      initialLocation: '/group/create',
      routes: [
        GoRoute(
          path: '/group/create',
          builder: (_, _) => const CreateGroupPage(),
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
        contactListPageViewModelProvider.overrideWith(() => contactNotifier),
        createGroupViewModelProvider.overrideWith(() => createNotifier),
      ],
      child: MaterialApp.router(routerConfig: router),
    );
  }

  testWidgets('建群成功 应 直达新群会话（断层 B 闭环）', (tester) async {
    await tester.pumpWidget(
      buildApp(
        contactNotifier: _FakeContactListVm(),
        createNotifier: _FakeCreateNotifier(),
      ),
    );

    // 选一名好友 + 填群名，满足 _create 的前置校验。
    // contact_select_list 已重构为 InkWell + Row + Checkbox(AbsorbPointer)，
    // 整行点击由 InkWell 接管（Checkbox 仅展示态，AbsorbPointer 防双触发），
    // 此处按好友名定位点击，命中 Row 内 InkWell 切换勾选。
    await tester.tap(find.text('Bob'));
    await tester.enterText(find.byType(TextField), '新群');
    await tester.tap(find.byType(TextButton));
    await tester.pumpAndSettle();

    expect(find.text('CHAT:group:99'), findsOneWidget);
  });

  testWidgets('建群 未输入群名称 应 不调用 create 且不导航', (tester) async {
    final create = _NoopCreateNotifier();
    await tester.pumpWidget(
      buildApp(contactNotifier: _FakeContactListVm(), createNotifier: create),
    );
    // 不选好友、不输名字，直接点创建。
    await tester.tap(find.byType(TextButton));
    await tester.pumpAndSettle();
    // 前置校验拦截：既不创建也不跳转（错误横幅依赖全局 Overlay，测试环境不挂载）。
    expect(create.createCalled, isFalse);
    expect(find.text('CHAT:'), findsNothing);
  });

  testWidgets('建群 未选择好友 应 不调用 create 且不导航', (tester) async {
    final create = _NoopCreateNotifier();
    await tester.pumpWidget(
      buildApp(contactNotifier: _FakeContactListVm(), createNotifier: create),
    );
    await tester.enterText(find.byType(TextField), '新群');
    await tester.tap(find.byType(TextButton));
    await tester.pumpAndSettle();
    expect(create.createCalled, isFalse);
    expect(find.text('CHAT:'), findsNothing);
  });

  testWidgets('建群失败 应 显示错误且不导航', (tester) async {
    await tester.pumpWidget(
      buildApp(
        contactNotifier: _FakeContactListVm(),
        createNotifier: _ErrorCreateNotifier(),
      ),
    );
    await tester.tap(find.text('Bob'));
    await tester.enterText(find.byType(TextField), '新群');
    await tester.tap(find.byType(TextButton));
    await tester.pumpAndSettle();
    // 错误态由 ref.listen(CreateGroupPageError) 转为顶部错误横幅。
    expect(find.text('建群失败了'), findsOneWidget);
    expect(find.text('CHAT:'), findsNothing);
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

class _FakeCreateNotifier extends CreateGroupPageNotifier {
  @override
  CreateGroupPageState scopedBuild() => const CreateGroupPageIdle();

  @override
  Future<String?> create(String name, List<int> memberUids) async {
    state = const CreateGroupPageSuccess('group:99');
    return 'group:99';
  }
}

/// 前置校验不通过时 create 不会被调用；这里记录调用，验证校验分支。
class _NoopCreateNotifier extends CreateGroupPageNotifier {
  bool createCalled = false;

  @override
  CreateGroupPageState scopedBuild() => const CreateGroupPageIdle();

  @override
  Future<String?> create(String name, List<int> memberUids) async {
    createCalled = true;
    return null;
  }
}

/// create 直接置为错误态，模拟服务端建群失败。
class _ErrorCreateNotifier extends CreateGroupPageNotifier {
  @override
  CreateGroupPageState scopedBuild() => const CreateGroupPageIdle();

  @override
  Future<String?> create(String name, List<int> memberUids) async {
    state = const CreateGroupPageError('建群失败了');
    return null;
  }
}
