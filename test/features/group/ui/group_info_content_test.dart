import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/models/group_member_model.dart';
import 'package:nebula_flutter/features/group/data/models/group_model.dart';
import 'package:nebula_flutter/features/group/providers/group_info_view_model.dart';
import 'package:nebula_flutter/core/theme/app_theme.dart';
import 'package:nebula_flutter/features/group/ui/group_info_content.dart';
import 'package:nebula_flutter/generated/nebula/group/group.pbenum.dart';

void main() {
  testWidgets('群资料页 点击进入群聊 应 触发 onEnterChat 回调', (tester) async {
    // 放大视口，使群资料内容整体可见，避免滚动触发 EasyRefresh 动画。
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);

    var entered = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: GroupInfoContent(
          group: const GroupModel(
            groupId: 'group:55',
            name: '测试群',
            ownerUid: 1,
            createdAt: 0,
          ),
          members: const [],
          isOwner: false,
          currentUserId: 1,
          vm: GroupInfoPageNotifier(),
          theme: ThemeData.light(),
          onRefresh: () async => true,
          onInviteMembers: () {},
          onEditName: (_) {},
          onKick: (_, _) {},
          onLeave: (_) {},
          onEnterChat: () => entered = true,
        ),
      ),
    );

    await tester.tap(find.widgetWithText(FilledButton, '进入群聊'));
    await tester.pumpAndSettle();
    expect(entered, isTrue);
  });

  testWidgets('群资料页 进行中操作时 进入群聊按钮 应 禁用', (tester) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);

    var entered = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: GroupInfoContent(
          group: const GroupModel(
            groupId: 'group:55',
            name: '测试群',
            ownerUid: 1,
            createdAt: 0,
          ),
          members: const [],
          isOwner: false,
          currentUserId: 1,
          isOperating: true, // 正在执行踢人/邀请/退出
          vm: GroupInfoPageNotifier(),
          theme: ThemeData.light(),
          onRefresh: () async => true,
          onInviteMembers: () {},
          onEditName: (_) {},
          onKick: (_, _) {},
          onLeave: (_) {},
          onEnterChat: () => entered = true,
        ),
      ),
    );

    // 禁用态点击不触发回调。
    await tester.tap(find.widgetWithText(FilledButton, '进入群聊'));
    await tester.pumpAndSettle();
    expect(entered, isFalse);
  });

  testWidgets('群资料页 多成员 应 经 SliverList 渲染全部成员', (tester) async {
    // 放大视口，使群资料内容整体可见，避免滚动触发 EasyRefresh 动画。
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);

    const members = [
      GroupMemberModel(
        uid: 1,
        groupId: 'group:55',
        username: 'alice',
        displayName: 'Alice',
        role: GroupMemberRole.OWNER,
        joinedAt: 0,
      ),
      GroupMemberModel(
        uid: 2,
        groupId: 'group:55',
        username: 'bob',
        displayName: 'Bob',
        joinedAt: 0,
      ),
      GroupMemberModel(
        uid: 3,
        groupId: 'group:55',
        username: 'carol',
        displayName: 'Carol',
        joinedAt: 0,
      ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: GroupInfoContent(
          group: const GroupModel(
            groupId: 'group:55',
            name: '测试群',
            ownerUid: 1,
            createdAt: 0,
            memberCount: 3,
          ),
          members: members,
          isOwner: true,
          currentUserId: 1,
          vm: GroupInfoPageNotifier(),
          theme: ThemeData.light(),
          onRefresh: () async => true,
          onInviteMembers: () {},
          onEditName: (_) {},
          onKick: (_, _) {},
          onLeave: (_) {},
          onEnterChat: () {},
        ),
      ),
    );

    await tester.pumpAndSettle();

    // 标题与全部成员经 SliverList 正常渲染（非 shrinkWrap 嵌套，单滚动上下文）。
    expect(find.text('群成员'), findsOneWidget);
    expect(find.text('Alice'), findsOneWidget);
    expect(find.text('Bob'), findsOneWidget);
    expect(find.text('Carol'), findsOneWidget);
  });
}
