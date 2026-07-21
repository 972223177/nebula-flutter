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
      await verifier.migrateAndValidate(db, 8);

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
      await verifier.migrateAndValidate(db, 8);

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
      await verifier.migrateAndValidate(db, 8);

      final fr = await db.select(db.friendRequests).get();
      expect(fr, hasLength(1));
      expect(fr.singleWhere((r) => r.fromUid == 10).status, 1); // accepted → ACCEPTED
      expect(fr.singleWhere((r) => r.fromUid == 10).fromUsername, 'Alice');
    });
  });
}
