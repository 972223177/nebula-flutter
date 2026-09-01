import 'package:drift_dev/api/migrations_native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/generated/nebula/conversation/conversation.pbenum.dart';

import '../../../schemas/schema.dart';

void main() {
  group('AppDatabase 迁移', () {
    late SchemaVerifier verifier;

    setUp(() {
      // GeneratedHelper 由 `dart run drift_dev schema generate` 生成,
      // 内含 v7/v8 两版表结构,供 schemaAt / migrateAndValidate 重建 schema。
      verifier = SchemaVerifier(GeneratedHelper());
    });

    test('v7 → v8: conversations.type text→int 枚举值且数据无损', () async {
      final schema = await verifier.schemaAt(7);

      // 在 v7 快照(旧 text 类型)中插入代表性旧数据。
      // type 旧取值: 'group' / 'single' / 'private' / 空串(默认值场景下可能为空)。
      schema.rawDatabase.execute('''
        INSERT INTO conversations
          (conversation_id, user_id, type, name, last_message_ts,
           last_updated_at, unread_count, last_read_msg_id)
        VALUES
          ('c_group',  '1', 'group',   '群A',   1000, 2000, 5, 42),
          ('c_single', '1', 'single',  '单聊B', 1001, 2001, 0, 7),
          ('c_priv',   '1', 'private', '单聊C', NULL, 2002, 2, NULL),
          ('c_empty',  '1', '',        '空类型', 1003, 2003, 9, 1);
      ''');

      // 跑真实 onUpgrade(7→8),并校验最终 schema 与 v8 参考一致。
      final db = AppDatabase(schema.newConnection());
      addTearDown(() => db.close());
      await verifier.migrateAndValidate(db, 10);

      final rows = await db.select(db.conversations).get();
      expect(rows, hasLength(4));

      Conversation row(String id) =>
          rows.singleWhere((r) => r.conversationId == id);

      // CASE 转换: 'group'→2(GROUP), 其余('single'/'private'/空)→1(PRIVATE)。
      expect(row('c_group').type, ConversationType.GROUP.value);
      expect(row('c_single').type, ConversationType.PRIVATE.value);
      expect(row('c_priv').type, ConversationType.PRIVATE.value);
      expect(row('c_empty').type, ConversationType.PRIVATE.value);

      // 其余列在 ALTER+回填过程中应保持完好(无数据丢失)。
      expect(row('c_group').name, '群A');
      expect(row('c_group').unreadCount, 5);
      expect(row('c_group').lastReadMsgId, 42);
      expect(row('c_single').lastMessageTs, 1001);
      expect(row('c_priv').lastMessageTs, isNull);
      expect(row('c_priv').unreadCount, 2);
      expect(row('c_empty').unreadCount, 9);
    });

    test('v6 → v8: friend_requests.status 与 conversations.type 均 text→int 且数据无损',
        () async {
      final schema = await verifier.schemaAt(6);

      // v6 旧数据: friend_requests.status 为 text, conversations.type 为 text。
      // 用 snake_case 真实列名(与 Drift 默认映射一致),驱动完整 v7+v8 迁移。
      schema.rawDatabase.execute('''
        INSERT INTO friend_requests
          (from_uid, to_uid, message, status, from_username, from_avatar, created_at)
        VALUES
          (10, 20, 'hi',     'accepted', 'Alice', 'urlA', 100),
          (11, 21, NULL,     'rejected', 'Bob',   NULL,   101),
          (12, 22, 'yo',     'pending',  'Cara',  'urlC', 102),
          (13, 23, NULL,     'unknown',  NULL,    NULL,   103);
      ''');
      schema.rawDatabase.execute('''
        INSERT INTO conversations
          (conversation_id, user_id, type, name, last_message_ts,
           last_updated_at, unread_count, last_read_msg_id)
        VALUES
          ('c_group',  '1', 'group',   '群A',   1000, 2000, 5, 42),
          ('c_single', '1', 'single',  '单聊B', 1001, 2001, 0, 7);
      ''');

      // 跑真实 onUpgrade(6→8): 先 v7(friend_requests) 再 v8(conversations)。
      final db = AppDatabase(schema.newConnection());
      addTearDown(() => db.close());
      await verifier.migrateAndValidate(db, 10);

      // friend_requests.status: text → int 枚举值 (PENDING=0/ACCEPTED=1/REQUEST_REJECTED=2)。
      final fr = await db.select(db.friendRequests).get();
      expect(fr, hasLength(4));
      expect(fr.singleWhere((r) => r.fromUid == 10).status, 1); // accepted → ACCEPTED
      expect(fr.singleWhere((r) => r.fromUid == 11).status, 2); // rejected → REJECTED
      expect(fr.singleWhere((r) => r.fromUid == 12).status, 0); // pending → ELSE 0
      expect(fr.singleWhere((r) => r.fromUid == 13).status, 0); // unknown → ELSE 0
      expect(fr.singleWhere((r) => r.fromUid == 10).fromUsername, 'Alice'); // 其余列无损
      expect(fr.singleWhere((r) => r.fromUid == 11).fromAvatar, isNull);

      // conversations.type: text → int 枚举值。
      final rows = await db.select(db.conversations).get();
      expect(rows, hasLength(2));
      expect(
        rows.singleWhere((r) => r.conversationId == 'c_group').type,
        ConversationType.GROUP.value,
      );
      expect(
        rows.singleWhere((r) => r.conversationId == 'c_single').type,
        ConversationType.PRIVATE.value,
      );
      expect(rows.singleWhere((r) => r.conversationId == 'c_group').name, '群A');
    });

    test('v6 → v9: group_members.role 与 messages.messageType text→int 且数据无损 + FTS5 触发器重建', () async {
      final schema = await verifier.schemaAt(6);

      // v6/v7/v8 阶段 group_members.role 与 messages.message_type 均为 text,
      // 插入代表性旧字符串数据,验证 CASE 映射回填到 int 枚举值。
      schema.rawDatabase.execute('''
        INSERT INTO group_members
          (group_id, uid, username, display_name, role, joined_at, updated_at)
        VALUES
          ('g1', 1, 'alice', 'Alice', 'owner',  1000, 1000),
          ('g1', 2, 'bob',   'Bob',   'admin',  1001, 1001),
          ('g1', 3, 'cara',  'Cara',  'member', 1002, 1002),
          ('g1', 4, 'dan',   'Dan',   'unknown',1003, 1003);
      ''');
      schema.rawDatabase.execute('''
        INSERT INTO messages
          (local_id, conversation_id, msg_id, sender_uid, content,
           message_type, status, client_ts, server_ts, receiver_uid, seq)
        VALUES
          ('m1', 'c1', 100, 1, 'hi',     'TEXT_AND_IMAGE', 1, 1000, 1000, 2, 1),
          ('m2', 'c1', 101, 1, 'hello',  'TEXT',           1, 1001, 1001, 2, 2),
          ('m3', 'c1', 102, 2, 'image',  'IMAGE',          1, 1002, 1002, 1, 3),
          ('m4', 'c1', 103, 2, 'file',   'FILE',           1, 1003, 1003, 1, 4);
      ''');

      // 跑真实 onUpgrade(6→9),触发 v7 + v8 + v9 全链路。
      final db = AppDatabase(schema.newConnection());
      addTearDown(() => db.close());
      await verifier.migrateAndValidate(db, 10);

      // group_members.role: 'owner'→1(OWNER)/'admin'→2(ADMIN)/其余→3(MEMBER)。
      final members = await db.select(db.groupMembers).get();
      expect(members, hasLength(4));
      int roleOf(int uid) => members.singleWhere((m) => m.uid == uid).role;
      expect(roleOf(1), 1); // owner
      expect(roleOf(2), 2); // admin
      expect(roleOf(3), 3); // member
      expect(roleOf(4), 3); // unknown → ELSE MEMBER

      // messages.message_type: 'TEXT_AND_IMAGE'→1,其余→0(TEXT)。
      final msgs = await db.select(db.messages).get();
      expect(msgs, hasLength(4));
      int typeOf(String lid) => msgs.singleWhere((m) => m.localId == lid).messageType;
      expect(typeOf('m1'), 1); // TEXT_AND_IMAGE → 1
      expect(typeOf('m2'), 0); // TEXT → 0
      expect(typeOf('m3'), 0); // IMAGE → ELSE TEXT (0)
      expect(typeOf('m4'), 0); // FILE  → ELSE TEXT (0)

      // 其余列无损:
      expect(msgs.singleWhere((m) => m.localId == 'm1').content, 'hi');
      expect(members.singleWhere((m) => m.uid == 1).displayName, 'Alice');

      // FTS5 触发器重建(v9 BLOCKER 防御):
      // messages 表被 rename+createTable 后,原 messages_ai/ad/au 触发器
      // 若失效,新消息将不再同步到 messages_fts,搜索静默失命中。必须断言存在。
      final triggers = await db.customSelect(
        "SELECT name FROM sqlite_master WHERE type = 'trigger' "
        "AND name IN ('messages_ai', 'messages_ad', 'messages_au')",
      ).get();
      expect(triggers.map((r) => r.read<String>('name')).toSet(),
          {'messages_ai', 'messages_ad', 'messages_au'},
          reason: 'v9 迁移后必须保留 3 个 FTS5 同步触发器');
    });

    test('v9→v10 迁移: ai_assistant_messages 加 user_id 列并回填隔离键', () async {
      // 从 v9 schema 起库（含遗留的无 user_id 的 ai_assistant_messages）。
      final schema = await verifier.schemaAt(9);

      // 模拟升级前遗留的 AI 助手消息（无 user_id 列）。
      schema.rawDatabase.execute('''
        INSERT INTO ai_assistant_messages (id, role, content, created_at, token_count)
        VALUES
          ('a1', 'user',      'hi a',   1000, 5),
          ('a2', 'assistant', 'hi b',   1001, 8),
          ('a3', 'user',      'hi c',   1002, 3);
      ''');

      // 跑真实 onUpgrade(9→10): rename→createTable→索引→回填 '0'→DROP old。
      final db = AppDatabase(schema.newConnection());
      addTearDown(() => db.close());
      await verifier.migrateAndValidate(db, 10);

      // 历史遗留数据回填为匿名占位 '0'(与 getCurrentUserId() 为 null 时兜底一致)。
      final rows = await db
          .customSelect(
            'SELECT id, user_id, role, content, created_at, token_count '
            'FROM ai_assistant_messages ORDER BY created_at',
          )
          .get();
      expect(rows, hasLength(3));
      expect(rows.map((r) => r.read<String>('user_id')).toSet(), {'0'},
          reason: 'v10 迁移必须把遗留行的 user_id 回填为 0');
      expect(rows.map((r) => r.read<String>('id')), {'a1', 'a2', 'a3'});
      expect(rows.first.read<String>('content'), 'hi a'); // 其余列无损

      // 索引 idx_ai_msg_user_created 必须存在(v10 BLOCKER 防御)。
      final index = await db.customSelect(
        "SELECT name FROM sqlite_master WHERE type = 'index' "
        "AND name = 'idx_ai_msg_user_created'",
      ).get();
      expect(index, hasLength(1),
          reason: 'v10 迁移后必须存在 idx_ai_msg_user_created 索引');
    });

    test('v9→v10 幂等: ai_assistant_messages_old 残留时可重跑不卡死', () async {
      final schema = await verifier.schemaAt(9);

      // 模拟上次 v10 迁移在 INSERT 阶段失败后的磁盘状态:
      // 旧数据已落在 ai_assistant_messages_old,新空表已建,user_version 未推进。
      schema.rawDatabase.execute('''
        INSERT INTO ai_assistant_messages
          (id, role, content, created_at, token_count)
        VALUES ('x1', 'user', 'stuck', 100, 1);
      ''');
      schema.rawDatabase.execute(
        'ALTER TABLE ai_assistant_messages RENAME TO ai_assistant_messages_old',
      );
      // 还原真实失败场景: 迁移在 createTable 前 DROP INDEX(删掉 _old 上的索引),
      // 而 createTable 后走 CREATE INDEX IF NOT EXISTS 重建。
      schema.rawDatabase.execute('DROP INDEX IF EXISTS idx_ai_msg_user_created');

      // 再次启动进入 v10 分支,必须幂等重跑不报"表已存在"。
      final db = AppDatabase(schema.newConnection());
      addTearDown(() => db.close());
      await verifier.migrateAndValidate(db, 10);

      final rows = await db
          .customSelect('SELECT id, user_id FROM ai_assistant_messages')
          .get();
      expect(rows, hasLength(1));
      expect(rows.first.read<String>('id'), 'x1');
      expect(rows.first.read<String>('user_id'), '0');
    });

    test('v10 → v14: model_integrity_baselines 建表且可锚定读写（v14 BLOCKER 防御）',
        () async {
      // v14 是被改块起点（`from < 14`）；起点 10 ≤ 14，真实执行到 v14 建表。
      // 注意：v11-v13 快照缺失（历史提交未生成），GeneratedHelper 仅含
      // [6..10, 14]，故起点取 10 而非 13——仍能覆盖 v14 迁移分支。
      final schema = await verifier.schemaAt(10);

      final db = AppDatabase(schema.newConnection());
      addTearDown(() => db.close());
      await verifier.migrateAndValidate(db, 14);

      // 表存在 + 列结构正确（Drift 生成列名：size_bytes / mtime_ms / verified_at）。
      final dao = db.modelIntegrityBaselinesDao;
      await dao.anchorBaseline(
        id: 'minicpm5',
        sha256: 'a' * 64,
        sizeBytes: 1024,
        mtimeMs: 123,
        source: 'download',
      );
      final row = await dao.baselineFor('minicpm5');
      expect(row, isNotNull);
      expect(row!.sha256, 'a' * 64);
      expect(row.sizeBytes, 1024);
      expect(row.mtimeMs, 123);
      expect(row.source, 'download');

      // 锚定可重复（insertOnConflictUpdate 幂等）。
      await dao.anchorBaseline(
        id: 'minicpm5',
        sha256: 'b' * 64,
        sizeBytes: 2048,
        mtimeMs: 456,
        source: 'firstUse',
      );
      final updated = await dao.baselineFor('minicpm5');
      expect(updated!.sha256, 'b' * 64);
      expect(updated.sizeBytes, 2048);
    });

    test('v6 部分失败恢复: friend_requests_old 残留时可重跑不卡死', () async {
      final schema = await verifier.schemaAt(6);

      // 模拟上次 v7 迁移在 INSERT 阶段失败后的磁盘状态:
      // 旧 text 数据落在 friend_requests_old,新空 friend_requests(int) 已建,
      // 且 user_version 未推进。下次启动会再次进入 v7 分支。
      schema.rawDatabase.execute('''
        INSERT INTO friend_requests
          (from_uid, to_uid, message, status, from_username, created_at)
        VALUES (10, 20, 'hi', 'accepted', 'Alice', 100);
      ''');
      schema.rawDatabase.execute(
        'ALTER TABLE friend_requests RENAME TO friend_requests_old',
      );
      // 还原真实失败场景: 原迁移在 createTable 前 DROP INDEX(删掉 _old 上的索引),
      // 而 createTable 不建索引 → 磁盘上 friend_requests(新空表)无索引。
      schema.rawDatabase.execute(
        'DROP INDEX IF EXISTS idx_req_to_status_created',
      );
      schema.rawDatabase.execute('''
        CREATE TABLE friend_requests (
          request_id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
          from_uid INTEGER NOT NULL,
          to_uid INTEGER NOT NULL,
          message TEXT,
          status INTEGER NOT NULL DEFAULT 0,
          from_username TEXT,
          from_avatar TEXT,
          created_at INTEGER NOT NULL
        );
      ''');

      // 守卫应检测到 friend_requests_old 残留 → 还原原始表 → 重跑迁移,不抛异常。
      final db = AppDatabase(schema.newConnection());
      addTearDown(() => db.close());
      await verifier.migrateAndValidate(db, 10);

      final fr = await db.select(db.friendRequests).get();
      expect(fr, hasLength(1));
      expect(fr.singleWhere((r) => r.fromUid == 10).status, 1); // accepted → ACCEPTED
      expect(fr.singleWhere((r) => r.fromUid == 10).fromUsername, 'Alice');
    });
  });
}
