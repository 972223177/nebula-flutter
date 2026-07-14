import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:nebula_flutter/features/group/data/models/group_model.dart';
import 'package:nebula_flutter/features/group/providers/group_info_view_model.dart';
import 'package:nebula_flutter/features/group/ui/group_info_page.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    _FakeGroupInfoNotifier.loadCount = 0;
  });

  testWidgets('群信息页 进入时 应 由 initState 触发一次首屏加载并进入 Ready',
      (tester) async {
    final router = GoRouter(
      initialLocation: '/group/group:55',
      routes: [
        GoRoute(
          path: '/group/:groupId',
          builder: (_, state) => GroupInfoPage(
            groupId: state.pathParameters['groupId']!,
          ),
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
          groupInfoViewModelProvider.overrideWith(() => _FakeGroupInfoNotifier()),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    // 首屏加载由 initState 触发，恰好一次。
    expect(_FakeGroupInfoNotifier.loadCount, 1);
    // 已进入 Ready，群名可见（证明首屏加载未被丢失）。
    expect(find.text('测试群'), findsOneWidget);
  });

  testWidgets('群信息页 点击进入群聊 应 pushReplacement 直达群会话',
      (tester) async {
    final router = GoRouter(
      initialLocation: '/group/group:55',
      routes: [
        GoRoute(
          path: '/group/:groupId',
          builder: (_, state) => GroupInfoPage(
            groupId: state.pathParameters['groupId']!,
          ),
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
          groupInfoViewModelProvider.overrideWith(() => _FakeGroupInfoNotifier()),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, '进入群聊'));
    await tester.pumpAndSettle();

    // groupId 即会话 ID，pushReplacement 后栈顶落在该会话页。
    expect(find.text('CHAT:group:55'), findsOneWidget);
  });
}

/// 直接返回 Ready 态，避免触发真实 groupNotifier / Drift。
class _FakeGroupInfoNotifier extends GroupInfoPageNotifier {
  static int loadCount = 0;

  @override
  GroupInfoPageState scopedBuild() => const GroupInfoPageReady(
        group: GroupModel(
          groupId: 'group:55',
          name: '测试群',
          ownerUid: 1,
          createdAt: 0,
        ),
        members: [],
        currentUserId: 1,
        isOwner: false,
      );

  @override
  Future<void> loadGroup(String groupId) async {
    loadCount++;
    // 模拟真实网络加载的异步延迟，使 state= 发生在 initState 之后，
    // 避免 Riverpod「build 期间修改 provider」断言（真实 loadGroup 因首句 await 天然延迟）。
    await Future<void>.value();
    // 不触发真实 groupNotifier，仅置为就绪态。
    state = scopedBuild();
  }
}
