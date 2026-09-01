import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/auth/token_manager.dart';
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart';
import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/features/ai_assistant/data/models/assistant_session_model.dart';
import 'package:nebula_flutter/features/ai_assistant/data/repositories/assistant_session_repo.dart';
import 'package:nebula_flutter/features/ai_assistant/providers/ai_assistant_entry_provider.dart';
import 'package:nebula_flutter/features/ai_assistant/providers/persona_provider.dart';

class _FakeTokenManager implements TokenManager {
  @override
  int? getCurrentUserId() => 1;
  @override
  String? getToken() => 'fake';
  @override
  bool hasToken() => true;
  @override
  bool isTokenExpired() => false;
  @override
  Future<void> saveToken(String t) async {}
  @override
  Future<void> clearToken() async {}
  @override
  Future<void> saveUserId(int uid) async {}
}

void main() {
  group('aiAssistantEntryPreviewProvider 消息概要', () {
    late AppDatabase db;
    late AssistantSessionRepo repo;

    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      repo = AssistantSessionRepo(
        db.assistantSessionsDao,
        db.assistantPersonasDao,
        db.assistantSessionMessagesDao,
        '1',
      );
    });

    tearDown(() async => await db.close());

    ProviderContainer buildContainer() {
      return ProviderContainer(overrides: [
        assistantSessionRepoProvider.overrideWithValue(repo),
        tokenManagerProvider.overrideWithValue(_FakeTokenManager()),
      ]);
    }

    test('默认会话无消息 应 返回 null(→ UI 显示引导文案)', () async {
      final c = buildContainer();
      addTearDown(c.dispose);
      await repo.ensureDefaultSession();
      // autoDispose provider 需有活跃监听，否则 read(future) 会被立即 dispose
      final sub = c.listen<AsyncValue<String?>>(
        aiAssistantEntryPreviewProvider,
        (_, _) {},
      );

      final preview = await c.read(aiAssistantEntryPreviewProvider.future);
      expect(preview, isNull);
      sub.close();
    });

    test('默认会话有消息 应 返回最后一条消息内容(与 lastMessagePreview 语义一致)', () async {
      final c = buildContainer();
      addTearDown(c.dispose);
      final sessionId = await repo.ensureDefaultSession();
      await repo.appendMessage(
        AssistantSessionMessage(
          id: 'm1',
          userId: '1',
          sessionId: sessionId,
          role: AssistantMessageRole.user,
          content: '第一条',
          createdAt: 1,
          tokenCount: 0,
        ),
      );
      await repo.appendMessage(
        AssistantSessionMessage(
          id: 'm2',
          userId: '1',
          sessionId: sessionId,
          role: AssistantMessageRole.assistant,
          content: '第二条（最新）',
          createdAt: 2,
          tokenCount: 0,
        ),
      );
      final sub = c.listen<AsyncValue<String?>>(
        aiAssistantEntryPreviewProvider,
        (_, _) {},
      );

      final preview = await c.read(aiAssistantEntryPreviewProvider.future);
      expect(preview, '第二条（最新）');
      sub.close();
    });

    test('新消息追加 应 自动推送最新预览', () async {
      final c = buildContainer();
      addTearDown(c.dispose);
      final sessionId = await repo.ensureDefaultSession();
      final seen = <String?>[];
      final sub = c.listen<AsyncValue<String?>>(
        aiAssistantEntryPreviewProvider,
        (_, next) => seen.add(next.value),
        fireImmediately: true,
      );
      await repo.appendMessage(
        AssistantSessionMessage(
          id: 'm1',
          userId: '1',
          sessionId: sessionId,
          role: AssistantMessageRole.user,
          content: '早先消息',
          createdAt: 1,
          tokenCount: 0,
        ),
      );
      // 等 stream 推送
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(seen, contains('早先消息'));
      sub.close();
    });
  });
}
