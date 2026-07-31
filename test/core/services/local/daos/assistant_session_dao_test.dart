import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/core/services/local/daos/assistant_personas_dao.dart';
import 'package:nebula_flutter/core/services/local/daos/assistant_session_messages_dao.dart';
import 'package:nebula_flutter/core/services/local/daos/assistant_sessions_dao.dart';

/// Phase 7 T7 回归测试：验证 assistant_sessions / assistant_personas /
/// assistant_session_messages 三张表按 v11 建表成功，且**用户级隔离**生效
/// （不同 userId 互不串扰、不越权读取）。内存 SQLite 实例隔离。
void main() {
  late AppDatabase db;
  late AssistantSessionsDao sessionsDao;
  late AssistantPersonasDao personasDao;
  late AssistantSessionMessagesDao messagesDao;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    sessionsDao = db.assistantSessionsDao;
    personasDao = db.assistantPersonasDao;
    messagesDao = db.assistantSessionMessagesDao;
  });

  tearDown(() async {
    await db.close();
  });

  group('T7 v11 建表', () {
    test('三个 DAO 应能正常 upsert 不报错（表已建）', () async {
      await sessionsDao.upsert(const AssistantSessionRow(
        id: 's1',
        userId: 'u1',
        personaId: '',
        title: '',
        createdAt: 1,
        updatedAt: 1,
        isArchived: false,
      ));
      await personasDao.upsert(const AssistantPersonaRow(
        id: 'p1',
        userId: 'u1',
        name: '助手',
        avatarEmoji: '',
        description: '',
        systemPrompt: '',
        isBuiltin: false,
        sortOrder: 0,
        createdAt: 1,
        maxTokens: 2048,
      ));
      await messagesDao.upsert(const AssistantSessionMessageRow(
        id: 'm1',
        userId: 'u1',
        sessionId: 's1',
        role: 'user',
        content: 'hi',
        tokenCount: 0,
        createdAt: 1,
      ));
      expect(await sessionsDao.getAll('u1'), hasLength(1));
      expect(await personasDao.getAll('u1'), hasLength(1));
      expect(await messagesDao.getAll('u1', 's1'), hasLength(1));
    });
  });

  group('T7 用户级隔离 — sessions', () {
    test('u1 的数据不应被 u2 读取', () async {
      await sessionsDao.upsert(const AssistantSessionRow(
        id: 's1',
        userId: 'u1',
        personaId: '',
        title: '',
        createdAt: 1,
        updatedAt: 1,
        isArchived: false,
      ));
      expect(await sessionsDao.getAll('u2'), isEmpty);
      expect(await sessionsDao.getAll('u1'), hasLength(1));
    });

    test('deleteAll 仅清空指定账号', () async {
      await sessionsDao.upsert(const AssistantSessionRow(
        id: 's1',
        userId: 'u1',
        personaId: '',
        title: '',
        createdAt: 1,
        updatedAt: 1,
        isArchived: false,
      ));
      await sessionsDao.upsert(const AssistantSessionRow(
        id: 's2',
        userId: 'u2',
        personaId: '',
        title: '',
        createdAt: 1,
        updatedAt: 1,
        isArchived: false,
      ));
      await sessionsDao.deleteAll('u1');
      expect(await sessionsDao.getAll('u1'), isEmpty);
      expect(await sessionsDao.getAll('u2'), hasLength(1));
    });

    test('watchAll 仅推送当前账号', () async {
      final stream = sessionsDao.watchAll('u1');
      await sessionsDao.upsert(const AssistantSessionRow(
        id: 's1',
        userId: 'u2',
        personaId: '',
        title: '',
        createdAt: 1,
        updatedAt: 1,
        isArchived: false,
      ));
      final emitted = await stream.first;
      expect(emitted, isEmpty); // u2 的写入不应泄漏给 u1 的 stream
    });
  });

  group('T7 用户级隔离 — personas', () {
    test('不同账号 persona 不串扰', () async {
      await personasDao.upsert(const AssistantPersonaRow(
        id: 'p1',
        userId: 'u1',
        name: 'A',
        avatarEmoji: '',
        description: '',
        systemPrompt: '',
        isBuiltin: false,
        sortOrder: 0,
        createdAt: 1,
        maxTokens: 2048,
      ));
      expect(await personasDao.getAll('u2'), isEmpty);
      expect(await personasDao.getAll('u1'), hasLength(1));
    });

    test('内置 persona(userId=0) 与用户 persona 隔离共存', () async {
      await personasDao.upsert(const AssistantPersonaRow(
        id: 'builtin',
        userId: '0',
        name: '系统',
        avatarEmoji: '',
        description: '',
        systemPrompt: '',
        isBuiltin: true,
        sortOrder: 0,
        createdAt: 1,
        maxTokens: 2048,
      ));
      await personasDao.upsert(const AssistantPersonaRow(
        id: 'mine',
        userId: 'u1',
        name: '我的',
        avatarEmoji: '',
        description: '',
        systemPrompt: '',
        isBuiltin: false,
        sortOrder: 0,
        createdAt: 1,
        maxTokens: 2048,
      ));
      expect(await personasDao.getAll('u1'), hasLength(1));
      expect(await personasDao.getAll('0'), hasLength(1));
    });
  });

  group('T7 用户级隔离 — session_messages', () {
    test('不同账号 + 不同会话的消息不串扰', () async {
      await messagesDao.upsert(const AssistantSessionMessageRow(
        id: 'm1',
        userId: 'u1',
        sessionId: 's1',
        role: 'user',
        content: 'u1-s1',
        tokenCount: 0,
        createdAt: 1,
      ));
      expect(await messagesDao.getAll('u2', 's1'), isEmpty);
      expect(await messagesDao.getAll('u1', 's2'), isEmpty);
      expect(await messagesDao.getAll('u1', 's1'), hasLength(1));
    });

    test('deleteAll 仅清空指定会话', () async {
      await messagesDao.upsert(const AssistantSessionMessageRow(
        id: 'm1',
        userId: 'u1',
        sessionId: 's1',
        role: 'user',
        content: 'a',
        tokenCount: 0,
        createdAt: 1,
      ));
      await messagesDao.upsert(const AssistantSessionMessageRow(
        id: 'm2',
        userId: 'u1',
        sessionId: 's2',
        role: 'user',
        content: 'b',
        tokenCount: 0,
        createdAt: 2,
      ));
      await messagesDao.deleteAll('u1', 's1');
      expect(await messagesDao.getAll('u1', 's1'), isEmpty);
      expect(await messagesDao.getAll('u1', 's2'), hasLength(1));
    });

    test('upsertBatch 应一次性写入多条（T8 经此落盘摘要）', () async {
      await messagesDao.upsertBatch([
        const AssistantSessionMessageRow(
          id: 'm1',
          userId: 'u1',
          sessionId: 's1',
          role: 'user',
          content: 'a',
          tokenCount: 0,
          createdAt: 1,
        ),
        const AssistantSessionMessageRow(
          id: 'm2',
          userId: 'u1',
          sessionId: 's1',
          role: 'assistant',
          content: 'b',
          tokenCount: 0,
          createdAt: 2,
        ),
      ]);
      final rows = await messagesDao.getAll('u1', 's1');
      expect(rows, hasLength(2));
      expect(rows.map((r) => r.id), ['m1', 'm2']);
    });
  });
}
