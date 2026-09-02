import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/models/friend_model.dart';
import 'package:nebula_flutter/features/contact/ui/contact_select_list.dart';

void main() {
  final grouped = {
    'A': const [
      FriendModel(uid: 1, displayName: 'Alice'),
      FriendModel(uid: 2, displayName: 'Andy'),
    ],
    'B': const [
      FriendModel(uid: 3, displayName: 'Bob'),
    ],
  };

  Future<void> pumpList(
    WidgetTester tester, {
    Map<String, List<FriendModel>>? groupedFriends,
    Set<int>? selectedUids,
    ValueChanged<int>? onToggle,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 400,
            height: 600,
            child: ContactSelectList(
              groupedFriends: groupedFriends ?? grouped,
              selectedUids: selectedUids ?? const {},
              onToggle: onToggle,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('好友选择列表 应 按字母分组渲染头部与好友', (tester) async {
    await pumpList(tester);
    // 分组头（同时被右侧 LetterIndexBar 渲染，故用 findsWidgets 校验至少出现）。
    expect(find.text('A'), findsWidgets);
    expect(find.text('B'), findsWidgets);
    // 好友行（仅出现在列表项内，唯一）。
    expect(find.text('Alice'), findsOneWidget);
    expect(find.text('Andy'), findsOneWidget);
    expect(find.text('Bob'), findsOneWidget);
  });

  testWidgets('好友选择列表 应 虚拟化大数量列表且不溢出', (tester) async {
    final big = {
      for (int g = 0; g < 26; g++)
        String.fromCharCode(65 + g): [
          for (int i = 0; i < 50; i++)
            FriendModel(
              uid: g * 100 + i,
              displayName: '${String.fromCharCode(65 + g)}$i',
            ),
        ],
    };
    await pumpList(tester, groupedFriends: big);
    // ListView.builder 仅构建可视区，整表（1300 项）不会一次性构建导致溢出。
    expect(find.byType(ListView), findsOneWidget);
  });

  testWidgets('扁平化虚拟化 应 不构建视口外的组内好友行（回归：组内全量构建）', (
    tester,
  ) async {
    // 单组 50 人：旧实现「组内 Column 全量构建」会构建全部 50 个 tile；
    // 扁平化后按行惰性构建，视口（600 高 ≈ 12 行）外的行不应出现在树上。
    final big = {
      'A': [
        for (int i = 0; i < 50; i++)
          FriendModel(uid: i, displayName: 'A$i'),
      ],
    };
    await pumpList(tester, groupedFriends: big);
    expect(find.text('A0'), findsOneWidget);
    expect(find.text('A49'), findsNothing);
  });

  testWidgets('好友选择列表 选择模式 点击好友 应 触发 onToggle', (tester) async {
    var toggled = -1;
    await pumpList(tester, onToggle: (uid) => toggled = uid);
    await tester.tap(find.text('Alice'));
    await tester.pumpAndSettle();
    expect(toggled, 1);
  });

  testWidgets('好友选择列表 应 为好友 tile 与分组头分配稳定 key', (tester) async {
    await pumpList(tester);
    // 好友 tile 以 uid 为 key —— 好友增删/重排时仅受影响项重建(U5 收窄重建)。
    expect(find.byKey(const ValueKey('friend:1')), findsOneWidget); // Alice
    expect(find.byKey(const ValueKey('friend:2')), findsOneWidget); // Andy
    expect(find.byKey(const ValueKey('friend:3')), findsOneWidget); // Bob
    // 分组头以 letter 为 key。
    expect(find.byKey(const ValueKey('header:A')), findsOneWidget);
    expect(find.byKey(const ValueKey('header:B')), findsOneWidget);
  });
}
