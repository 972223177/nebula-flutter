import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/features/group/data/models/group_model.dart';
import 'package:nebula_flutter/features/group/providers/group_info_view_model.dart';
import 'package:nebula_flutter/features/group/ui/group_info_content.dart';

void main() {
  testWidgets('群资料页 点击进入群聊 应 触发 onEnterChat 回调', (tester) async {
    // 放大视口，使群资料内容整体可见，避免滚动触发 EasyRefresh 动画。
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);

    var entered = false;
    await tester.pumpWidget(
      MaterialApp(
        home: GroupInfoContent(
          group: GroupModel(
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
          onKick: (_, __) {},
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
        home: GroupInfoContent(
          group: GroupModel(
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
          onKick: (_, __) {},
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
}
