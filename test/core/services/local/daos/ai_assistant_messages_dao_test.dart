import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/core/services/local/daos/ai_assistant_messages_dao.dart';

/// H1 修复后回归测试：验证 AI 助手消息走 Drift 持久化（解决 SP 全表
/// 序列化热点）。每个测试用内存 SQLite 实例（[NativeDatabase.memory]）跑，
/// 不污染磁盘 / 不污染其他测试。
void main() {
  late AppDatabase db;
  late AiAssistantMessagesDao dao;

  AiAssistantMessageRow makeRow({
    String? id,
    String? role,
    String? content,
    int? createdAt,
    int? tokenCount,
    String userId = '0',
  }) {
    return AiAssistantMessageRow(
      id: id ?? 'msg-${DateTime.now().microsecondsSinceEpoch}',
      // 注入用户级隔离键（v10），默认 '0' 与测试账号一致
      userId: userId,
      role: role ?? 'user',
      content: content ?? 'hello',
      createdAt: createdAt ?? 0,
      tokenCount: tokenCount ?? 0,
    );
  }

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    dao = db.aiAssistantMessagesDao;
  });

  tearDown(() async {
    await db.close();
  });

  group('AiAssistantMessagesDao 单条 upsert', () {
    test('upsert 后 getAll 应返回 1 条', () async {
      await dao.upsert(makeRow(id: 'm1', content: 'first'));
      final rows = await dao.getAll('0');
      expect(rows, hasLength(1));
      expect(rows.first.id, 'm1');
      expect(rows.first.content, 'first');
    });

    test('同 id upsert 第二次应替换内容（不是新增）', () async {
      await dao.upsert(makeRow(id: 'm1', content: 'first'));
      await dao.upsert(makeRow(id: 'm1', content: 'updated'));
      final rows = await dao.getAll('0');
      expect(rows, hasLength(1));
      expect(rows.first.content, 'updated');
    });

    test('upsert 应保留 tokenCount', () async {
      await dao.upsert(
          makeRow(id: 'm1', content: 'first', tokenCount: 42));
      final rows = await dao.getAll('0');
      expect(rows.first.tokenCount, 42);
    });
  });

  group('AiAssistantMessagesDao 批量 upsert（事务）', () {
    test('upsertBatch 应一次性写入多条', () async {
      await dao.upsertBatch([
        makeRow(id: 'm1', createdAt: 100),
        makeRow(id: 'm2', createdAt: 200),
        makeRow(id: 'm3', createdAt: 300),
      ]);
      final rows = await dao.getAll('0');
      expect(rows, hasLength(3));
      // getAll 按 createdAt ASC 排序
      expect(rows.map((r) => r.id), ['m1', 'm2', 'm3']);
    });

    test('upsertBatch 空列表应 no-op 不报错', () async {
      await dao.upsertBatch([]);
      final rows = await dao.getAll('0');
      expect(rows, isEmpty);
    });

    test('upsertBatch 中重复 id 应替换内容', () async {
      await dao.upsertBatch([
        makeRow(id: 'm1', content: 'old1'),
        makeRow(id: 'm2', content: 'old2'),
      ]);
      await dao.upsertBatch([
        makeRow(id: 'm1', content: 'new1'),
      ]);
      final rows = await dao.getAll('0');
      expect(rows, hasLength(2));
      final m1 = rows.firstWhere((r) => r.id == 'm1');
      expect(m1.content, 'new1');
    });
  });

  group('AiAssistantMessagesDao delete', () {
    test('deleteById 应精确删除单条', () async {
      await dao.upsertBatch([
        makeRow(id: 'm1'),
        makeRow(id: 'm2'),
      ]);
      await dao.deleteById('0','m1');
      final rows = await dao.getAll('0');
      expect(rows.map((r) => r.id), ['m2']);
    });

    test('deleteById 不存在的 id 应返回 0 不报错', () async {
      await dao.upsertBatch([makeRow(id: 'm1')]);
      final affected = await dao.deleteById('0','nonexistent');
      expect(affected, 0);
    });

    test('deleteAll 应清空', () async {
      await dao.upsertBatch([
        makeRow(id: 'm1'),
        makeRow(id: 'm2'),
        makeRow(id: 'm3'),
      ]);
      await dao.deleteAll('0');
      expect(await dao.getAll('0'), isEmpty);
    });
  });

  group('AiAssistantMessagesDao watchAll（解决 H1 的关键）', () {
    test('upsert 后 watchAll Stream 应自动推送新数据', () async {
      final stream = dao.watchAll('0');
      // 第一次 emit（初始空表）
      final initial = await stream.first;
      expect(initial, isEmpty);

      await dao.upsert(makeRow(id: 'm1'));

      final afterFirst = await stream.first;
      expect(afterFirst, hasLength(1));
      expect(afterFirst.first.id, 'm1');
    });

    test('upsertBatch 后 watchAll 应一次性推所有变更', () async {
      final stream = dao.watchAll('0');
      await dao.upsertBatch([
        makeRow(id: 'm1'),
        makeRow(id: 'm2'),
      ]);
      final result = await stream.first;
      expect(result, hasLength(2));
    });

    test('deleteAll 后 watchAll 应推送空列表', () async {
      await dao.upsertBatch([makeRow(id: 'm1')]);
      final stream = dao.watchAll('0');

      await dao.deleteAll('0');

      final after = await stream.first;
      expect(after, isEmpty);
    });
  });

  group('AiAssistantMessagesDao FIFO 辅助方法', () {
    test('getIdsAsc 应按 createdAt 升序返回所有 id', () async {
      await dao.upsertBatch([
        makeRow(id: 'm3', createdAt: 300),
        makeRow(id: 'm1', createdAt: 100),
        makeRow(id: 'm2', createdAt: 200),
      ]);
      final ids = await dao.getIdsAsc('0');
      expect(ids, ['m1', 'm2', 'm3']);
    });

    test('getIdsAsc 空表应返回空列表', () async {
      expect(await dao.getIdsAsc('0'), isEmpty);
    });

    test('getIdsAsc 不返回 content 等大字段', () async {
      await dao.upsert(makeRow(id: 'm1', content: 'a' * 5000));
      final ids = await dao.getIdsAsc('0');
      expect(ids, ['m1']);
      // 仅返回 id 字符串（每条 ~32 字节），节省 IO
      expect(ids.first.length, lessThan(100));
    });
  });
}
