import 'package:fixnum/fixnum.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/grpc/cancel_token.dart';
import 'package:nebula_flutter/features/contact/providers/contact_notifier.dart';
import 'package:nebula_flutter/core/theme/app_theme.dart';
import 'package:nebula_flutter/features/contact/ui/add_friend_page.dart';
import 'package:nebula_flutter/generated/nebula/friend/friend.pb.dart';
import 'package:nebula_flutter/generated/nebula/user/user.pb.dart';

/// 隔离 ContactNotifier，仅 fake 搜索方法，绕过 DB / 推送订阅。
class _FakeContactNotifier extends ContactNotifier {
  List<UserBrief> users = [];

  @override
  ContactState scopedBuild() => const ContactLoading();

  @override
  Future<SearchUserResp> searchUser(
    String keyword, {
    CancelToken? cancelToken,
  }) async {
    return SearchUserResp(users: users);
  }

  @override
  Future<FriendBatchCheckRelationResp> batchCheckRelations(
    List<int> uids, {
    CancelToken? cancelToken,
  }) async {
    return FriendBatchCheckRelationResp();
  }
}

void main() {
  Future<void> pump(WidgetTester tester, _FakeContactNotifier fake) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [contactNotifierProvider.overrideWith(() => fake)],
        child: MaterialApp(
          theme: AppTheme.dark,
          home: const AddFriendPage(),
        ),
      ),
    );
  }

  testWidgets('添加好友页 搜索到结果 应 在列表中渲染用户', (tester) async {
    final fake = _FakeContactNotifier()
      ..users = [
        UserBrief(uid: Int64(1), displayName: 'Alice', username: 'alice'),
      ];
    await pump(tester, fake);
    await tester.enterText(find.byType(TextField), 'alice');
    // 等待防抖(300ms) + 搜索完成（轮询避免 pumpAndSettle 时序竞争）。
    for (int i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (find.text('Alice').evaluate().isNotEmpty) break;
    }
    // 排空 EasyRefresh 内部弹道模拟定时器（测试环境残留，非产品问题）。
    await tester.pumpAndSettle();
    // 结果以 displayName 渲染，且页面无溢出/异常（重构后单行列表正常挂载）。
    expect(find.text('Alice'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('添加好友页 搜索无结果 应 显示未找到用户', (tester) async {
    final fake = _FakeContactNotifier()..users = const [];
    await pump(tester, fake);
    await tester.enterText(find.byType(TextField), 'zzz');
    for (int i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (find.text('未找到用户').evaluate().isNotEmpty) break;
    }
    await tester.pumpAndSettle();
    expect(find.text('未找到用户'), findsOneWidget);
  });

  testWidgets('添加好友页 操作按钮 应满足 M3 最小尺寸 64x40', (tester) async {
    final fake = _FakeContactNotifier()
      ..users = [
        UserBrief(uid: Int64(1), displayName: 'Alice', username: 'alice'),
      ];
    await pump(tester, fake);
    await tester.enterText(find.byType(TextField), 'alice');
    for (int i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (find.text('Alice').evaluate().isNotEmpty) break;
    }
    await tester.pumpAndSettle();
    final btn = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, '添加'),
    );
    final minSize = btn.style?.minimumSize?.resolve({});
    expect(minSize, isNotNull);
    // M3 文字按钮最小 64×40，替换原野值 (0,32)。
    expect(minSize!.width, 64);
    expect(minSize.height, 40);
  });
}
