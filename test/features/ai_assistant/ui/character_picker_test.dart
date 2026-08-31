/// CharacterPicker（角色选择弹窗内容区）widget 测试。
///
/// 覆盖：角色列表渲染 / 当前选中标记 / 点击回调 / 内置角色长按不弹操作菜单 /
/// 自定义角色长按弹编辑删除菜单（此前 UI 层弹窗交互为测试盲区）。
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/features/ai_assistant/data/models/assistant_session_model.dart';
import 'package:nebula_flutter/features/ai_assistant/ui/widgets/character_picker.dart';

const _builtin = AssistantPersona(
  id: 'builtin_default',
  userId: '0',
  name: '默认',
  description: '友好、乐于助人的聊天伙伴',
  avatarEmoji: '🤖',
  isBuiltin: true,
  createdAt: 0,
);

const _custom = AssistantPersona(
  id: 'custom_1',
  userId: 'u',
  name: '我的角色',
  description: '自定义',
  avatarEmoji: '✨',
  createdAt: 1,
);

Widget _wrap({
  List<AssistantPersona> characters = const [_builtin, _custom],
  String? currentId = 'builtin_default',
  void Function(AssistantPersona)? onSelect,
  void Function(AssistantPersona)? onEditTap,
  void Function(AssistantPersona)? onDeleteTap,
}) {
  return MaterialApp(
    home: Scaffold(
      body: CharacterPicker(
        characters: characters,
        currentId: currentId,
        onSelect: onSelect ?? (_) {},
        onEditTap: onEditTap,
        onDeleteTap: onDeleteTap,
      ),
    ),
  );
}

void main() {
  testWidgets('应渲染全部角色（名称/描述/emoji）', (tester) async {
    await tester.pumpWidget(_wrap());
    expect(find.text('默认'), findsOneWidget);
    expect(find.text('友好、乐于助人的聊天伙伴'), findsOneWidget);
    expect(find.text('我的角色'), findsOneWidget);
    expect(find.text('自定义'), findsOneWidget);
    expect(find.text('🤖'), findsOneWidget);
    expect(find.text('✨'), findsOneWidget);
  });

  testWidgets('当前选中角色应显示 ✓ 标记，未选中不显示', (tester) async {
    await tester.pumpWidget(_wrap(currentId: 'builtin_default'));
    // 两个角色各一个 trailing 位置；仅当前选中者有 Icons.check。
    expect(find.byIcon(Icons.check), findsOneWidget);
  });

  testWidgets('点击角色应回调 onSelect 并携带该角色', (tester) async {
    AssistantPersona? selected;
    await tester.pumpWidget(_wrap(onSelect: (p) => selected = p));
    await tester.tap(find.text('我的角色'));
    expect(selected?.id, 'custom_1');
  });

  testWidgets('内置角色长按不应弹出编辑/删除菜单', (tester) async {
    var editCalls = 0;
    await tester.pumpWidget(_wrap(onEditTap: (_) => editCalls++));
    await tester.longPress(find.text('默认'));
    // 无操作菜单 → 无「编辑」「删除」条目。
    expect(find.text('编辑'), findsNothing);
    expect(find.text('删除'), findsNothing);
    expect(editCalls, 0);
  });

  testWidgets('自定义角色长按应弹编辑/删除菜单并回调', (tester) async {
    AssistantPersona? edited;
    AssistantPersona? deleted;
    await tester.pumpWidget(_wrap(
      onEditTap: (p) => edited = p,
      onDeleteTap: (p) => deleted = p,
    ));
    await tester.longPress(find.text('我的角色'));
    await tester.pumpAndSettle(); // 等 NebulaSheet 入场动画完成（滑入视口）
    expect(find.text('编辑'), findsOneWidget);
    expect(find.text('删除'), findsOneWidget);

    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();
    expect(edited?.id, 'custom_1');

    // 再长按 → 删除项也应回调。
    await tester.longPress(find.text('我的角色'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    expect(deleted?.id, 'custom_1');
  });
}
