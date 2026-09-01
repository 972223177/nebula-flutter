import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/features/ai_assistant/data/models/assistant_session_model.dart';
import 'package:nebula_flutter/features/ai_assistant/data/repositories/assistant_session_repo.dart';
import 'package:nebula_flutter/features/ai_assistant/data/repositories/character_role_repo.dart';

/// Phase 7 T10.1 验证：数据层全量迁移到 T7 体系。
///
/// 1. v12 历史搬迁：旧 ai_assistant_messages 按 userId 聚合进
///    assistant_session_messages（每用户一个 default session，personaId=''），
///    旧表保留不删（安全回退），且幂等不重复。
/// 2. seedBuiltinPersonas：把 CharacterRoleRepo.builtins 的 5 个内置语气角色
///    映射为 AssistantPersona（user_id='0'），幂等。
/// 3. ensureDefaultSession：每用户确保一个 personaId='' 的 default session。
void main() {
  late AppDatabase db;
  late AssistantSessionRepo repo;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    repo = AssistantSessionRepo(
      db.assistantSessionsDao,
      db.assistantPersonasDao,
      db.assistantSessionMessagesDao,
      'u1',
    );
  });

  tearDown(() async {
    await db.close();
  });

  group('v12 历史搬迁', () {
    test('旧 ai_assistant_messages 应按 userId 迁到 assistant_session_messages',
        () async {
      // v12 migration 已建 ai_assistant_messages 表，直接插旧数据
      await db.customStatement('''
        INSERT INTO ai_assistant_messages (id, user_id, role, content, token_count, created_at)
        VALUES ('m1', 'u1', 'user', '你好', 2, 100),
               ('m2', 'u1', 'assistant', ' hi', 3, 200),
               ('m3', 'u2', 'user', '别的用户', 2, 150)
      ''');

      // 2) 直接驱动搬迁
      await db.migrateAiAssistantHistory();

      // 3) 断言 u1 的两条消息进入新表
      final u1Rows = await db.customSelect(
        "SELECT * FROM assistant_session_messages WHERE user_id = 'u1' ORDER BY created_at",
      ).get();
      expect(u1Rows.length, 2);
      expect(u1Rows[0].data['role'], 'user');
      expect(u1Rows[0].data['content'], '你好');
      expect(u1Rows[0].data['session_id'], 'mig_u1');

      // u2 的消息独立搬迁
      final u2Rows = await db.customSelect(
        "SELECT * FROM assistant_session_messages WHERE user_id = 'u2'",
      ).get();
      expect(u2Rows.length, 1);

      // 4) default session 已建
      final sessions = await db.customSelect(
        "SELECT * FROM assistant_sessions WHERE id = 'mig_u1'",
      ).get();
      expect(sessions.length, 1);
      expect(sessions.first.data['persona_id'], '');

      // 5) 旧表保留（安全回退）
      final oldRows = await db.customSelect(
        'SELECT COUNT(*) AS c FROM ai_assistant_messages',
      ).get();
      expect((oldRows.first.data['c'] as int), 3);
    });

    test('重复驱动搬迁应幂等（目标表已有数据则不再拷贝）', () async {
      await db.customStatement('''
        INSERT INTO ai_assistant_messages (id, user_id, role, content, token_count, created_at)
        VALUES ('m1', 'u1', 'user', '你好', 2, 100)
      ''');
      await db.migrateAiAssistantHistory();
      await db.migrateAiAssistantHistory(); // 二次重跑
      final rows = await db.customSelect(
        "SELECT * FROM assistant_session_messages WHERE user_id = 'u1'",
      ).get();
      expect(rows.length, 1); // 不重复
    });
  });

  group('seedBuiltinPersonas', () {
    test('应把 5 个内置角色映射为 AssistantPersona(user_id=0) 且幂等', () async {
      await repo.seedBuiltinPersonas();
      // 内置角色写入 user_id='0'，需用 DAO 直接查（repo.watchPersonas 查当前 userId）
      final builtins = await db.assistantPersonasDao.getAll('0');
      expect(builtins.length, CharacterRoleRepo.builtins.length);

      // 字段映射正确
      final first = builtins.first;
      expect(first.id, CharacterRoleRepo.builtins.first.id);
      expect(first.name, CharacterRoleRepo.builtins.first.name);
      expect(first.avatarEmoji, CharacterRoleRepo.builtins.first.icon);
      expect(first.systemPrompt, CharacterRoleRepo.builtins.first.systemPrompt);
      expect(first.isBuiltin, isTrue);

      // 幂等：再跑一次数量不变
      await repo.seedBuiltinPersonas();
      final again = await db.assistantPersonasDao.getAll('0');
      expect(again.length, CharacterRoleRepo.builtins.length);
    });

    test('内置人格 prompt 相同但 avatarEmoji 为空 应 重新播种修复', () async {
      // 模拟早期版本播种的脏数据：prompt 与当前一致但 avatarEmoji=''。
      await repo.seedBuiltinPersonas();
      final first = CharacterRoleRepo.builtins.first;
      final rows = await db.assistantPersonasDao.getAll('0');
      final stale = rows.firstWhere((r) => r.id == first.id);
      await db.assistantPersonasDao.upsert(
        stale.copyWith(avatarEmoji: ''),
      );

      await repo.seedBuiltinPersonas();

      final healed = (await db.assistantPersonasDao.getAll('0'))
          .firstWhere((r) => r.id == first.id);
      expect(healed.avatarEmoji, first.icon,
          reason: 'avatarEmoji 纳入比对后，存量空 emoji 应被修复');
    });
  });

  group('ensureDefaultSession', () {
    test('无 session 时应创建 personaId 空的 default session', () async {
      final id = await repo.ensureDefaultSession();
      expect(id, isNotEmpty);
      final sessions = await repo.watchSessions().first;
      expect(sessions.any((s) => s.id == id && s.personaId.isEmpty), isTrue);
    });

    test('已存在 default session 时应返回同一 id（幂等）', () async {
      final a = await repo.ensureDefaultSession();
      final b = await repo.ensureDefaultSession();
      expect(a, b);
      final sessions = await repo.watchSessions().first;
      expect(sessions.where((s) => s.personaId.isEmpty).length, 1);
    });
  });

  group('会话消息持久化（Drift SSOT，H1 等价回归）', () {
    const sessionId = 's1';

    AssistantSessionMessage mkUser(String content) => AssistantSessionMessage.create(
          userId: 'u1',
          sessionId: sessionId,
          role: AssistantMessageRole.user,
          content: content,
        );

    Future<List<AssistantSessionMessage>> readFromDb(String sid) =>
        repo.loadMessages(sid);

    test('初始会话 DB 应为空', () async {
      expect(await readFromDb(sessionId), isEmpty);
    });

    test('appendMessage 应单条 INSERT（无全表序列化）', () async {
      await repo.appendMessage(mkUser('hello'));
      final db1 = await readFromDb(sessionId);
      expect(db1, hasLength(1));
      expect(db1.first.content, 'hello');
    });

    test('多次 appendMessage 应全部持久化', () async {
      for (var i = 0; i < 5; i++) {
        await repo.appendMessage(mkUser('m$i'));
      }
      final rows = await readFromDb(sessionId);
      expect(rows, hasLength(5));
      expect(rows.map((m) => m.content).toList(),
          ['m0', 'm1', 'm2', 'm3', 'm4']);
    });

    test('clearSession 应清空指定会话', () async {
      await repo.appendMessage(mkUser('x'));
      await repo.appendMessage(mkUser('y'));
      await repo.clearSession(sessionId);
      expect(await readFromDb(sessionId), isEmpty);
    });

    test('saveAll 应完全覆盖指定会话内容', () async {
      await repo.appendMessage(mkUser('old'));
      await repo.saveAll(sessionId, [mkUser('new1'), mkUser('new2')]);
      final rows = await readFromDb(sessionId);
      expect(rows, hasLength(2));
      final contents = rows.map((m) => m.content).toList()..sort();
      expect(contents, ['new1', 'new2']);
    });

    test('DB 即 SSOT（无 cache race）：append 后立即 loadMessages 应包含',
        () async {
      await repo.appendMessage(mkUser('first'));
      final messages = await repo.loadMessages(sessionId);
      expect(messages, hasLength(1));
      expect(messages.first.content, 'first');
    });

    test('saveAll 后立即 loadMessages 应包含新消息', () async {
      await repo.saveAll(sessionId, [mkUser('a'), mkUser('b')]);
      final messages = await repo.loadMessages(sessionId);
      expect(messages.map((m) => m.content), ['a', 'b']);
    });

    test('clearSession 后立即 loadMessages 应返回空', () async {
      await repo.appendMessage(mkUser('x'));
      await repo.clearSession(sessionId);
      expect(await repo.loadMessages(sessionId), isEmpty);
    });
  });

  group('用户级隔离（v10 红线，userId 维度）', () {
    const sessionId = 'shared';

    AssistantSessionMessage mk(String userId, String content) =>
        AssistantSessionMessage.create(
          userId: userId,
          sessionId: sessionId,
          role: AssistantMessageRole.user,
          content: content,
        );

    test('两个 userId 各自 append 后互相不可见', () async {
      final a = AssistantSessionRepo(
          db.assistantSessionsDao, db.assistantPersonasDao,
          db.assistantSessionMessagesDao, 'user_a');
      final b = AssistantSessionRepo(
          db.assistantSessionsDao, db.assistantPersonasDao,
          db.assistantSessionMessagesDao, 'user_b');
      await a.appendMessage(mk('user_a', 'from-a'));
      await b.appendMessage(mk('user_b', 'from-b'));

      final aMsgs = await a.loadMessages(sessionId);
      final bMsgs = await b.loadMessages(sessionId);
      expect(aMsgs, hasLength(1));
      expect(aMsgs.first.content, 'from-a');
      expect(bMsgs, hasLength(1));
      expect(bMsgs.first.content, 'from-b');
    });

    test('clearSession 按 userId 清空不误删他人', () async {
      final a = AssistantSessionRepo(
          db.assistantSessionsDao, db.assistantPersonasDao,
          db.assistantSessionMessagesDao, 'user_a');
      final b = AssistantSessionRepo(
          db.assistantSessionsDao, db.assistantPersonasDao,
          db.assistantSessionMessagesDao, 'user_b');
      await a.appendMessage(mk('user_a', 'a1'));
      await a.appendMessage(mk('user_a', 'a2'));
      await b.appendMessage(mk('user_b', 'b1'));

      await a.clearSession(sessionId);

      expect(await a.loadMessages(sessionId), isEmpty);
      final bMsgs = await b.loadMessages(sessionId);
      expect(bMsgs, hasLength(1));
      expect(bMsgs.first.content, 'b1');
    });
  });

  group('会话级隔离（新架构增量，sessionId 维度）', () {
    late AssistantSessionRepo a;
    late AssistantSessionRepo b;

    setUp(() {
      a = AssistantSessionRepo(db.assistantSessionsDao,
          db.assistantPersonasDao, db.assistantSessionMessagesDao, 'u1');
      b = AssistantSessionRepo(db.assistantSessionsDao,
          db.assistantPersonasDao, db.assistantSessionMessagesDao, 'u1');
    });

    test('同一用户不同 session 互不串扰', () async {
      await a.appendMessage(AssistantSessionMessage.create(
          userId: 'u1', sessionId: 'sess_x',
          role: AssistantMessageRole.user, content: 'x-msg'));
      await b.appendMessage(AssistantSessionMessage.create(
          userId: 'u1', sessionId: 'sess_y',
          role: AssistantMessageRole.user, content: 'y-msg'));

      final x = await a.loadMessages('sess_x');
      final y = await b.loadMessages('sess_y');
      expect(x, hasLength(1));
      expect(x.first.content, 'x-msg');
      expect(y, hasLength(1));
      expect(y.first.content, 'y-msg');
    });

    test('clearSession 只清本会话不波及同用户其他会话', () async {
      await a.appendMessage(AssistantSessionMessage.create(
          userId: 'u1', sessionId: 'sess_x',
          role: AssistantMessageRole.user, content: 'x1'));
      await b.appendMessage(AssistantSessionMessage.create(
          userId: 'u1', sessionId: 'sess_y',
          role: AssistantMessageRole.user, content: 'y1'));

      await a.clearSession('sess_x');

      expect(await a.loadMessages('sess_x'), isEmpty);
      final y = await b.loadMessages('sess_y');
      expect(y, hasLength(1));
      expect(y.first.content, 'y1');
    });
  });
}
