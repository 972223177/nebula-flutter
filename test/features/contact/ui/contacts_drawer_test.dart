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

  testWidgets('联系人抽屉 点击好友 应 跳转好友资料页 /contacts/:uid',
      (tester) async {
    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (_, __) => Scaffold(
            drawer: const ContactsDrawer(),
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () => Scaffold.of(ctx).openDrawer(),
                child: const Text('OPEN'),
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/contacts/:uid',
          builder: (_, state) =>
              Text('PROFILE:${state.pathParameters['uid']}'),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          contactListPageViewModelProvider
              .overrideWith(() => _FakeContactListVm()),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );

    await tester.tap(find.widgetWithText(ElevatedButton, 'OPEN'));
    await tester.pumpAndSettle();
    // 抽屉内点击好友 Bob (uid=5) → 跳转 /contacts/5。
    await tester.tap(find.text('Bob'));
    await tester.pumpAndSettle();

    expect(find.text('PROFILE:5'), findsOneWidget);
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
