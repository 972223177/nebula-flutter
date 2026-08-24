import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/core/services/local/database_provider.dart';
import 'package:nebula_flutter/core/services/llm/llm_providers.dart'
    show modelManagerProvider;
import 'package:nebula_flutter/features/ai_assistant/data/models/ai_chat_state.dart';
import 'package:nebula_flutter/features/ai_assistant/data/repositories/assistant_session_repo.dart';
import 'package:nebula_flutter/core/services/llm/external/external_query_repository.dart'
    show ExternalServiceGateway, externalServiceRepositoryProvider;
import 'package:nebula_flutter/generated/nebula/external/external_service.pb.dart';
import 'package:nebula_flutter/generated/nebula/external/skill_manifest.pb.dart';
import 'package:nebula_flutter/features/ai_assistant/providers/ai_assistant_notifier.dart';
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart'
    show tokenManagerProvider;
import 'package:nebula_flutter/core/services/auth/token_manager.dart';
import 'package:nebula_flutter/core/utils/providers.dart'
    show sharedPreferencesProvider;
import 'package:shared_preferences/shared_preferences.dart';

import 'ai_assistant_notifier_test.dart' show FakeModelManager;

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

class _FakeExternalService implements ExternalServiceGateway {
  @override
  Future<ListToolsResult> listTools({
    String? category,
    bool onlyAvailable = false,
    List<String>? names,
    String? searchKeyword,
  }) async => ListToolsResult(tools: [], versionHash: 'test');
  @override
  Future<CallToolResult> callTool(String name, String arguments) async =>
      CallToolResult(resultJson: '{}', isError: false);

  @override
  Future<ListSkillManifestsResult> listSkills({List<String>? ids}) async =>
      ListSkillManifestsResult(manifests: [], skillsVersionHash: 'test');
}

void main() {
  late ProviderContainer container;
  late AppDatabase db;
  late AssistantSessionRepo repo;
  late AIAssistantNotifier notifier;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    db = AppDatabase(NativeDatabase.memory());
    repo = AssistantSessionRepo(
      db.assistantSessionsDao,
      db.assistantPersonasDao,
      db.assistantSessionMessagesDao,
      '0',
    );
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        tokenManagerProvider.overrideWithValue(_FakeTokenManager()),
        modelManagerProvider.overrideWithValue(FakeModelManager()),
        externalServiceRepositoryProvider
            .overrideWithValue(_FakeExternalService()),
        sharedPreferencesProvider.overrideWithValue(prefs),
      ],
    );
    notifier = container.read(aiAssistantNotifierProvider.notifier);
  });

  tearDown(() async {
    // 等待 build() 内 unawaited(_seedAndInit()) 完成，避免关闭 db 后其
    // pending future 访问已关闭 db 抛 "Can't re-open a database after closing it"。
    await notifier.ready;
    await db.close();
    container.dispose();
  });

  group('AI 助手 U1 边界（空回复不落库）', () {
    test('空字符串不触发生成、不落库', () async {
      // 等待初始化完成（跳过 AiRestoring）
      for (var i = 0; i < 100; i++) {
        if (container.read(aiAssistantNotifierProvider) is! AiRestoring) break;
        await Future.delayed(const Duration(milliseconds: 10));
      }
      notifier.sendMessage('');
      await Future.delayed(const Duration(milliseconds: 100));
      final stored =
          await repo.loadMessages((notifier.state as AiWelcome).sessionId);
      expect(stored, isEmpty, reason: 'U1：空回复不应落库');
    });

    test('纯空白字符视为空', () async {
      for (var i = 0; i < 100; i++) {
        if (container.read(aiAssistantNotifierProvider) is! AiRestoring) break;
        await Future.delayed(const Duration(milliseconds: 10));
      }
      notifier.sendMessage('   ');
      await Future.delayed(const Duration(milliseconds: 100));
      final stored =
          await repo.loadMessages((notifier.state as AiWelcome).sessionId);
      expect(stored, isEmpty);
    });
  });
}
