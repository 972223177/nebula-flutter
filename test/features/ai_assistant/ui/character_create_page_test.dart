import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/features/ai_assistant/data/models/character_role.dart';
import 'package:nebula_flutter/features/ai_assistant/data/repositories/character_role_repo.dart';
import 'package:nebula_flutter/features/ai_assistant/providers/character_role_provider.dart';
import 'package:nebula_flutter/features/ai_assistant/ui/character_create_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  // 注入可控 repo 并打开 [CharacterCreatePage]（创建或编辑）。
  Future<CharacterRoleRepo> openPage(
    WidgetTester tester,
    CharacterRole? editRole,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final repo = CharacterRoleRepo();
    await repo.init(prefs);
    if (editRole != null) await repo.addCustom(editRole);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [characterRoleRepoProvider.overrideWithValue(repo)],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () => Navigator.of(ctx).push(
                  MaterialPageRoute(
                    builder: (_) => CharacterCreatePage(editRole: editRole),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return repo;
  }

  group('CharacterCreatePage 落库（修复 M2 创建漏调 addCustom）', () {
    testWidgets('创建模式 保存 应 调用 addCustom 持久化新角色', (tester) async {
      final repo = await openPage(tester, null);

      await tester.enterText(
        find.byType(TextField).at(0),
        '知心姐姐',
      );
      await tester.enterText(
        find.byType(TextField).at(2),
        '你是一个温柔的姐姐',
      );
      await tester.pumpAndSettle();

      final saveBtn = find.widgetWithText(TextButton, '保存');
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      final custom = repo.getAll().where((r) => !r.isBuiltin).toList();
      expect(custom, hasLength(1), reason: '创建角色应已落库');
      expect(custom.first.name, '知心姐姐');
      expect(custom.first.isBuiltin, isFalse);
    });

    testWidgets('编辑模式 保存 应 调用 update 替换同名角色（id 不变）',
        (tester) async {
      final editRole = const CharacterRole(
        id: 'custom_1',
        name: '旧名',
        icon: '🤖',
        description: 'd',
        systemPrompt: 'x',
        isBuiltin: false,
      );
      final repo = await openPage(tester, editRole);

      // 编辑页预填旧名，改成新名。
      await tester.enterText(find.byType(TextField).at(0), '新名');
      await tester.enterText(find.byType(TextField).at(2), '新 prompt');

      await tester.tap(find.widgetWithText(TextButton, '保存'));
      await tester.pumpAndSettle();

      final updated =
          repo.getAll().where((r) => r.id == 'custom_1').toList();
      expect(updated, hasLength(1), reason: '编辑应就地替换而非新增');
      expect(updated.first.name, '新名');
    });
  });
}
