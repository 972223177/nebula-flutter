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

  testWidgets('建群成功 应 直达新群会话（断层 B 闭环）', (tester) async {
    final router = GoRouter(
      initialLocation: '/group/create',
      routes: [
        GoRoute(
          path: '/group/create',
          builder: (_, __) => const CreateGroupPage(),
        ),
        GoRoute(
          path: '/conversations/:conversationId',
          builder: (_, state) => Scaffold(
            body: Text('CHAT:${state.pathParameters['conversationId']}'),
          ),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          contactListPageViewModelProvider
              .overrideWith(() => _FakeContactListVm()),
          createGroupViewModelProvider
              .overrideWith(() => _FakeCreateNotifier()),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );

    // 选一名好友 + 填群名，满足 _create 的前置校验。
    await tester.tap(find.byType(CheckboxListTile));
    await tester.enterText(find.byType(TextField), '新群');
    await tester.tap(find.byType(TextButton));
    await tester.pumpAndSettle();

    expect(find.text('CHAT:group:99'), findsOneWidget);
  });
}

class _FakeContactListVm extends ContactListPageNotifier {
  @override
  ContactListPageState scopedBuild() => ContactListPageReady(
        friends: const [FriendModel(uid: 5, displayName: 'Bob')],
        groupedFriends: {
          'B': const [FriendModel(uid: 5, displayName: 'Bob')],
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
