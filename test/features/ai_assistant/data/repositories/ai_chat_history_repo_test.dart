import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/features/ai_assistant/data/models/ai_message.dart';
import 'package:nebula_flutter/features/ai_assistant/data/repositories/ai_chat_history_repo.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// H1 修复后回归测试：验证 [AiChatHistoryRepo] 已切换到 Drift 持久化。
///
/// DB 是 SSOT（无 cache），每个测试用 [readFromDb] 直接验证 DB 真实状态。
/// 不依赖 Stream 推送时序。
void main() {
  late AppDatabase db;
  late AiChatHistoryRepo repo;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase(NativeDatabase.memory());
    repo = AiChatHistoryRepo(db.aiAssistantMessagesDao);
  });

  tearDown(() async {
    await db.close();
  });

  AiMessage mkUser(String content) =>
      AiMessage.create(role: AiMessageRole.user, content: content);

  /// 通过 DAO 直接读取 DB（SSOT 验证）
  Future<List<AiMessage>> readFromDb() async {
    final rows = await db.aiAssistantMessagesDao.getAll();
    return rows.map((row) => AiMessage(
          id: row.id,
          role: AiMessageRole.values.firstWhere(
            (r) => r.name == row.role,
            orElse: () => AiMessageRole.user,
          ),
          content: row.content,
          createdAt: row.createdAt,
          tokenCount: row.tokenCount,
        )).toList();
  }

  group('AiChatHistoryRepo Drift 持久化（解决 H1）', () {
    test('初始 DB 应为空', () async {
      expect(await readFromDb(), isEmpty);
    });

    test('append 应单条 INSERT（无全表序列化）', () async {
      await repo.append(mkUser('hello'));
      final db1 = await readFromDb();
      expect(db1, hasLength(1));
      expect(db1.first.content, 'hello');
    });

    test('多次 append 应全部持久化', () async {
      for (var i = 0; i < 5; i++) {
        await repo.append(mkUser('m$i'));
      }
      final db = await readFromDb();
      expect(db, hasLength(5));
      expect(db.map((m) => m.content).toList(),
          ['m0', 'm1', 'm2', 'm3', 'm4']);
    });

    test('clear 应清空 DB', () async {
      await repo.append(mkUser('x'));
      await repo.append(mkUser('y'));
      await repo.clear();
      expect(await readFromDb(), isEmpty);
    });

    test('saveAll 应完全覆盖 DB 内容', () async {
      await repo.append(mkUser('old'));
      await repo.saveAll([mkUser('new1'), mkUser('new2')]);
      final db = await readFromDb();
      expect(db, hasLength(2));
      final contents = db.map((m) => m.content).toList()..sort();
      expect(contents, ['new1', 'new2']);
    });

    test('append 不再走 SP（Drift 接管持久化）', () async {
      await repo.append(mkUser('test'));
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('ai_assistant_messages'), isNull,
          reason: 'Drift 接管后不应再写 SP');
    });

    test('saveAll 应按 kMaxMessages FIFO 截断', () async {
      final list =
          List.generate(600, (i) => mkUser('m$i'));
      await repo.saveAll(list);
      final db = await readFromDb();
      expect(db, hasLength(500));
      expect(db.first.content, 'm100');
      expect(db.last.content, 'm599');
    });

    test('append 连续 10 次总耗时应在合理范围', () async {
      final sw = Stopwatch()..start();
      for (var i = 0; i < 10; i++) {
        await repo.append(mkUser('m$i'));
      }
      sw.stop();
      // Drift 行级 INSERT 应该是亚毫秒级，但留点余量
      expect(sw.elapsedMilliseconds, lessThan(2000));
    });
  });

  group('DB 即 SSOT（无 cache race）', () {
    test('append 后立即 loadAll 应包含新消息', () async {
      await repo.append(mkUser('first'));
      final messages = await repo.loadAll();
      expect(messages, hasLength(1));
      expect(messages.first.content, 'first');
    });

    test('saveAll 后立即 loadAll 应包含新消息', () async {
      await repo.saveAll([mkUser('a'), mkUser('b')]);
      final messages = await repo.loadAll();
      expect(messages.map((m) => m.content), ['a', 'b']);
    });

    test('clear 后立即 loadAll 应返回空', () async {
      await repo.append(mkUser('x'));
      await repo.clear();
      expect(await repo.loadAll(), isEmpty);
    });

    test('loadAll 应返回 unmodifiable List（防外部污染）', () async {
      await repo.saveAll([mkUser('a')]);
      final messages = await repo.loadAll();
      expect(() => messages.add(mkUser('b')), throwsUnsupportedError);
    });

    test('重复 append 后只保留最新 kMaxMessages 条（FIFO）', () async {
      for (var i = 0; i < 600; i++) {
        await repo.append(mkUser('m$i'));
      }
      expect(await readFromDb(), hasLength(500));
    });
  });
}
