import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/core/services/local/database_provider.dart';
import 'package:nebula_flutter/features/ai_assistant/data/models/assistant_session_model.dart';
import 'package:nebula_flutter/features/ai_assistant/data/repositories/assistant_session_repo.dart';
import 'package:nebula_flutter/features/ai_assistant/providers/persona_provider.dart';
import 'package:nebula_flutter/features/ai_assistant/ui/character_create_page.dart';
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart'
    show tokenManagerProvider;
import 'package:nebula_flutter/core/services/auth/token_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeTokenManager implements TokenManager {
  @override
  int? getCurrentUserId() => 0;
  bool get isAuthenticated => true;
  @override
  String? getToken() => 'fake';
  @override
  bool hasToken() => true;
  @override
  bool isTokenExpired() => false;
  @override
  Future<void> clearToken() async {}
  @override
  Future<void> saveToken(String t) async {}
  @override
  Future<void> saveUserId(int uid) async {}
}

void main() {
  late AppDatabase db;
  late AssistantSessionRepo repo;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase(NativeDatabase.memory());
    repo = AssistantSessionRepo(
      db.assistantSessionsDao,
      db.assistantPersonasDao,
      db.assistantSessionMessagesDao,
      '0',
    );
  });

  tearDown(() async {
    await db.close();
  });

  Future<void> openPage(
    WidgetTester tester,
    AssistantPersona? editPersona,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          tokenManagerProvider.overrideWithValue(_FakeTokenManager()),
          assistantSessionRepoProvider.overrideWithValue(repo),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () => Navigator.of(ctx).push(
                  MaterialPageRoute(
                    builder: (_) => CharacterCreatePage(editPersona: editPersona),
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
  }

  group('CharacterCreatePage 落库（T7 体系：AssistantPersona/upsertPersona）', () {
    testWidgets('创建模式 保存 应 upsertPersona 持久化新角色', (tester) async {
      await openPage(tester, null);

      await tester.enterText(find.byType(TextField).at(0), '知心姐姐');
      await tester.enterText(find.byType(TextField).at(2), '你是一个温柔的姐姐');
      await tester.pumpAndSettle();

      final saveBtn = find.widgetWithText(TextButton, '保存');
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      final custom = (await repo.loadPersonas()).where((p) => !p.isBuiltin).toList();
      expect(custom, hasLength(1), reason: '创建角色应已落库');
      expect(custom.first.name, '知心姐姐');
      expect(custom.first.isBuiltin, isFalse);
    });

    testWidgets('编辑模式 保存 应 就地替换（id 不变）', (tester) async {
      final editPersona = const AssistantPersona(
        id: 'custom_1',
        userId: 'test-user',
        name: '旧名',
        avatarEmoji: '🤖',
        description: 'd',
        systemPrompt: 'x',
        createdAt: 0,
        isBuiltin: false,
      );
      await openPage(tester, editPersona);

      await tester.enterText(find.byType(TextField).at(0), '新名');
      await tester.enterText(find.byType(TextField).at(2), '新 prompt');

      await tester.tap(find.widgetWithText(TextButton, '保存'));
      await tester.pumpAndSettle();

      final updated =
          (await repo.loadPersonas()).where((p) => p.id == 'custom_1').toList();
      expect(updated, hasLength(1), reason: '编辑应就地替换而非新增');
      expect(updated.first.name, '新名');
    });
  });
}
