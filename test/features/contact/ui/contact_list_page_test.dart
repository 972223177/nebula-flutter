import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/utils/pinyin_helper.dart';
import 'package:nebula_flutter/features/contact/data/models/friend_model.dart';
import 'package:nebula_flutter/features/contact/providers/contact_notifier.dart';
import 'package:nebula_flutter/features/contact/ui/contact_list_page.dart';

// ==========================================================================
// Test Helpers
// ==========================================================================

/// Fake ContactNotifier — 扩展自 ContactNotifier 以兼容类型系统
class FakeContactNotifier extends ContactNotifier {
  final ContactState _fakeState;

  FakeContactNotifier(this._fakeState);

  @override
  ContactState build() => _fakeState;
}

Widget buildContactListApp(ContactState state) {
  return ProviderScope(
    overrides: [
      contactNotifierProvider.overrideWith(
        () => FakeContactNotifier(state),
      ),
    ],
    child: const MaterialApp(
      home: ContactListPage(),
    ),
  );
}

ContactLoaded createContactLoaded({
  bool hasUnreadRequests = false,
}) {
  final friends = [
    FriendModel(uid: 1, displayName: 'Alice'),
    FriendModel(uid: 2, displayName: 'Bob'),
    FriendModel(uid: 3, displayName: 'Charlie'),
  ];
  return ContactLoaded(
    friends: friends,
    groupedFriends: groupFriendsByPinyin(friends),
    hasUnreadRequests: hasUnreadRequests,
  );
}

// ==========================================================================
// Tests
// ==========================================================================

void main() {
  testWidgets('ContactListPage loading 状态 应显示加载指示器', (tester) async {
    await tester.pumpWidget(
      buildContactListApp(const ContactLoading()),
    );

    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  testWidgets('ContactListPage 显示好友列表', (tester) async {
    await tester.pumpWidget(
      buildContactListApp(createContactLoaded()),
    );

    await tester.pump();

    // 验证好友名出现在 widget tree 中
    expect(find.text('Alice'), findsOneWidget);
    expect(find.text('Bob'), findsOneWidget);
    expect(find.text('Charlie'), findsOneWidget);
  });

  testWidgets('有未读请求时显示红点', (tester) async {
    await tester.pumpWidget(
      buildContactListApp(createContactLoaded(hasUnreadRequests: true)),
    );

    await tester.pump();

    // 验证红点指示器存在 — 好友申请条目旁有红点
    // 红点是 Container(width: 10, height: 10, BoxDecoration(shape: BoxShape.circle))
    // 检测 Container 红点的存在（不依赖具体颜色值）
    final redDots = find.byWidgetPredicate((widget) {
      if (widget is Container) {
        final constraints = widget.constraints;
        if (constraints is BoxConstraints &&
            constraints.maxWidth == 10.0 &&
            constraints.maxHeight == 10.0) {
          final decoration = widget.decoration;
          if (decoration is BoxDecoration &&
              decoration.shape == BoxShape.circle) {
            return true;
          }
        }
      }
      return false;
    });

    expect(redDots, findsOneWidget);
  });

  testWidgets('无未读请求时不显示红点', (tester) async {
    await tester.pumpWidget(
      buildContactListApp(createContactLoaded(hasUnreadRequests: false)),
    );

    await tester.pump();

    // 验证红点 Container 不存在
    final redDots = find.byWidgetPredicate((widget) {
      if (widget is Container) {
        final constraints = widget.constraints;
        if (constraints is BoxConstraints &&
            constraints.maxWidth == 10.0 &&
            constraints.maxHeight == 10.0) {
          final decoration = widget.decoration;
          if (decoration is BoxDecoration &&
              decoration.shape == BoxShape.circle) {
            return true;
          }
        }
      }
      return false;
    });

    expect(redDots, findsNothing);
  });

  testWidgets('错误状态 应显示错误信息', (tester) async {
    await tester.pumpWidget(
      buildContactListApp(const ContactError(message: '网络异常')),
    );

    await tester.pump();

    expect(find.textContaining('网络异常'), findsOneWidget);
  });
}
