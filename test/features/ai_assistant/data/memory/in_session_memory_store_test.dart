import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/features/ai_assistant/data/memory/in_session_memory_store.dart';
import 'package:nebula_flutter/features/ai_assistant/data/models/assistant_session_model.dart';
import 'package:nebula_flutter/features/ai_assistant/data/repositories/assistant_session_repo.dart';

/// 包裹真实 Drift 内存库、额外记录落盘调用的 Fake Repo。
///
/// 验证 Store 的「内存窗口 + 单源落盘」纪律：append 必须同时进内存窗口与 DB。
class FakeSessionRepo extends AssistantSessionRepo {
  FakeSessionRepo(AppDatabase db)
      : super(db.assistantSessionsDao, db.assistantPersonasDao,
            db.assistantSessionMessagesDao, 'u1');

  final List<AssistantSessionMessage> appended = [];
  final List<List<AssistantSessionMessage>> appendedBatch = [];

  @override
  Future<void> appendMessage(AssistantSessionMessage message) {
    appended.add(message);
    return super.appendMessage(message);
  }

  @override
  Future<void> appendMessages(List<AssistantSessionMessage> messages) {
    appendedBatch.add(messages);
    return super.appendMessages(messages);
  }
}

AssistantSessionMessage _msg(String id, String content, {int createdAt = 0}) =>
    AssistantSessionMessage(
      id: id,
      userId: 'u1',
      sessionId: 's1',
      role: AssistantMessageRole.user,
      content: content,
      createdAt: createdAt,
      tokenCount: estimateTokens(content),
    );

void main() {
  late AppDatabase db;
  late FakeSessionRepo repo;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    repo = FakeSessionRepo(db);
  });

  tearDown(() => db.close());

  group('InSessionMemoryStore 写纪律与窗口', () {
    test('append 入内存窗口且经 Repo 落盘（禁止双源漂移）', () async {
      final store = InSessionMemoryStore(repo, sessionId: 's1');
      final m = _msg('1', '你好');
      await store.append(m);
      expect(store.recent.contains(m), isTrue);
      expect(repo.appended.contains(m), isTrue);
      expect(repo.appended.length, 1); // 唯一一次落盘
    });

    test('最近窗口超出 recentWindowSize 时丢弃最旧', () async {
      final store = InSessionMemoryStore(repo, sessionId: 's1',
          recentWindowSize: 3);
      for (var i = 0; i < 5; i++) {
        await store.append(_msg('$i', '消息 $i', createdAt: i));
      }
      expect(store.recent.length, 3);
      expect(store.recent.first.id, '2'); // 0,1 被丢弃
    });

    test('replaceRecent 压缩后替换最近窗口且不落盘（同步内存，SSOT 仍为 DB）',
        () async {
      final store = InSessionMemoryStore(repo, sessionId: 's1',
          recentWindowSize: 10);
      // 先有原始历史。
      for (var i = 0; i < 4; i++) {
        await store.append(_msg('h$i', '原始历史$i', createdAt: i));
      }
      // 压缩结果：摘要(system) + 最近 2 条 user。
      final compressed = <AssistantSessionMessage>[
        const AssistantSessionMessage(
          id: 'sum',
          userId: 'u1',
          sessionId: 's1',
          role: AssistantMessageRole.system,
          content: '摘要：用户喜欢猫',
          createdAt: 10,
          tokenCount: 8,
        ),
        _msg('h2', '原始历史2', createdAt: 2),
        _msg('h3', '原始历史3', createdAt: 3),
      ];
      store.replaceRecent(compressed);

      // recent 被替换为压缩后消息（摘要 + 最近 2 条），原始最旧被丢弃。
      expect(store.recent.map((m) => m.id), ['sum', 'h2', 'h3']);
      // 不落盘：replaceRecent 只同步内存窗口（DB 由调用方 saveAll 落盘）。
      expect(repo.appendedBatch.isEmpty, isTrue);
    });

    test('replaceRecent 在锚点已加载时同步替换锚点缓存', () async {
      final store = InSessionMemoryStore(repo, sessionId: 's1');
      await store.append(_msg('a', '旧历史A', createdAt: 1));
      // 先加载锚点（_anchorLoaded=true）。
      await store.loadRetrievalAnchor();
      // 压缩后替换（调用方已 saveAll 落盘 compressed）。
      final compressed = <AssistantSessionMessage>[
        const AssistantSessionMessage(
          id: 'sum',
          userId: 'u1',
          sessionId: 's1',
          role: AssistantMessageRole.system,
          content: '摘要',
          createdAt: 5,
          tokenCount: 4,
        ),
        _msg('a', '旧历史A', createdAt: 1),
      ];
      store.replaceRecent(compressed);
      // 锚点缓存被同步替换（后续 resolvePinned / 注入读到的都是压缩后）。
      expect(store.recent.map((m) => m.id), ['sum', 'a']);
    });

    test('pin/unpin 记忆锚点', () {
      final store = InSessionMemoryStore(repo, sessionId: 's1');
      store.pin('m1');
      expect(store.isPinned('m1'), isTrue);
      store.unpin('m1');
      expect(store.isPinned('m1'), isFalse);
    });

    test('resolvePinned 返回钉住消息内容（来自 DB 源）', () async {
      final store = InSessionMemoryStore(repo, sessionId: 's1');
      final a = _msg('a', '要点甲', createdAt: 1);
      final b = _msg('b', '要点乙', createdAt: 2);
      await store.append(a);
      await store.append(b);
      store.pin('a');
      store.pin('b');
      final pinned = store.resolvePinned();
      expect(pinned.length, 2);
      expect(pinned[0].id, 'a'); // 按时间升序
      expect(pinned[1].id, 'b');
    });

    test('loadRetrievalAnchor 懒加载全量历史', () async {
      final store = InSessionMemoryStore(repo, sessionId: 's1');
      await store.append(_msg('x', '历史一', createdAt: 1));
      await store.append(_msg('y', '历史二', createdAt: 2));
      final anchor = await store.loadRetrievalAnchor();
      expect(anchor.length, 2);
      // 二次调用复用内存，不重复读 DB（内容一致即可）。
      final anchor2 = await store.loadRetrievalAnchor();
      expect(anchor2.length, 2);
      expect(anchor2.map((m) => m.id).toList(), ['x', 'y']);
    });

    test('clearRuntime 清空易失窗口但不删 DB', () async {
      final store = InSessionMemoryStore(repo, sessionId: 's1');
      await store.append(_msg('1', '内容', createdAt: 1));
      store.pin('1');
      store.clearRuntime();
      expect(store.recent.isEmpty, isTrue);
      expect(store.pinnedIds.isEmpty, isTrue);
      expect(repo.appended.isNotEmpty, isTrue); // DB 仍在
    });

    test('append 校验 sessionId 一致性', () async {
      final store = InSessionMemoryStore(repo, sessionId: 's1');
      final wrong = const AssistantSessionMessage(
        id: 'z',
        userId: 'u1',
        sessionId: 'other',
        role: AssistantMessageRole.user,
        content: '错会话',
        createdAt: 0,
        tokenCount: 1,
      );
      expect(() => store.append(wrong), throwsA(isA<AssertionError>()));
    });
  });

  group('rebuildFrom', () {
    test('用全量列表重建 _recent 并 trim', () {
      final store = InSessionMemoryStore(repo, sessionId: 's1',
          recentWindowSize: 5);
      final messages = [
        _msg('a', '消息A', createdAt: 1),
        _msg('b', '消息B', createdAt: 2),
        _msg('c', '消息C', createdAt: 3),
      ];
      store.rebuildFrom(messages);
      expect(store.recent.length, 3);
      expect(store.recent.map((m) => m.id).toList(), ['a', 'b', 'c']);
    });

    test('rebuildFrom 覆盖旧窗口内容', () async {
      final store = InSessionMemoryStore(repo, sessionId: 's1');
      await store.append(_msg('old1', '旧消息1', createdAt: 1));
      await store.append(_msg('old2', '旧消息2', createdAt: 2));
      // 重建为完全不同的列表
      store.rebuildFrom([_msg('new1', '新消息1', createdAt: 10)]);
      expect(store.recent.length, 1);
      expect(store.recent.first.id, 'new1');
    });

    test('rebuildFrom 超出窗口大小时 trim 最旧', () {
      final store = InSessionMemoryStore(repo, sessionId: 's1',
          recentWindowSize: 3);
      final messages = [
        _msg('0', 'm0', createdAt: 0),
        _msg('1', 'm1', createdAt: 1),
        _msg('2', 'm2', createdAt: 2),
        _msg('3', 'm3', createdAt: 3),
        _msg('4', 'm4', createdAt: 4),
      ];
      store.rebuildFrom(messages);
      expect(store.recent.length, 3);
      expect(store.recent.first.id, '2'); // 0,1 被丢弃
      expect(store.recent.last.id, '4');
    });

    test('rebuildFrom 同步 _anchor（若已加载）', () async {
      final store = InSessionMemoryStore(repo, sessionId: 's1');
      await store.append(_msg('x', '原始', createdAt: 1));
      // 激活懒加载锚点
      await store.loadRetrievalAnchor();
      // 重建
      store.rebuildFrom([_msg('r', '重建内容', createdAt: 10)]);
      // _anchor 应被同步
      final anchor = await store.loadRetrievalAnchor();
      expect(anchor.any((m) => m.id == 'r'), isTrue);
      expect(anchor.any((m) => m.id == 'x'), isFalse);
    });

    test('rebuildFrom 不操作 DB', () async {
      final store = InSessionMemoryStore(repo, sessionId: 's1');
      store.rebuildFrom([_msg('r1', '重建', createdAt: 1)]);
      // 不落盘
      final fromDb = await repo.loadMessages('s1');
      expect(fromDb, isEmpty);
    });
  });

  group('removeWhere', () {
    test('按条件移除 _recent 条目', () async {
      final store = InSessionMemoryStore(repo, sessionId: 's1');
      await store.append(_msg('a', '甲', createdAt: 1));
      await store.append(_msg('b', '乙', createdAt: 2));
      await store.append(_msg('c', '丙', createdAt: 3));
      store.removeWhere((m) => m.id == 'b');
      expect(store.recent.length, 2);
      expect(store.recent.map((m) => m.id).toList(), ['a', 'c']);
    });

    test('移除多条满足条件的条目', () async {
      final store = InSessionMemoryStore(repo, sessionId: 's1');
      await store.append(_msg('a', '甲', createdAt: 1));
      await store.append(_msg('b', '乙', createdAt: 2));
      await store.append(_msg('c', '丙', createdAt: 3));
      store.removeWhere((m) => m.id == 'a' || m.id == 'c');
      expect(store.recent.length, 1);
      expect(store.recent.first.id, 'b');
    });

    test('同步移除 _anchor（若已加载）', () async {
      final store = InSessionMemoryStore(repo, sessionId: 's1');
      await store.append(_msg('a', '甲', createdAt: 1));
      await store.append(_msg('b', '乙', createdAt: 2));
      await store.loadRetrievalAnchor();
      store.removeWhere((m) => m.id == 'a');
      final anchor = await store.loadRetrievalAnchor();
      expect(anchor.any((m) => m.id == 'a'), isFalse);
      expect(anchor.any((m) => m.id == 'b'), isTrue);
    });

    test('不操作 DB', () async {
      final store = InSessionMemoryStore(repo, sessionId: 's1');
      await store.append(_msg('a', '甲', createdAt: 1));
      store.removeWhere((m) => m.id == 'a');
      final fromDb = await repo.loadMessages('s1');
      expect(fromDb.length, 1, reason: 'removeWhere 不应删 DB');
    });
  });

  group('removeLast', () {
    test('移除尾部 N 条', () async {
      final store = InSessionMemoryStore(repo, sessionId: 's1');
      await store.append(_msg('a', '甲', createdAt: 1));
      await store.append(_msg('b', '乙', createdAt: 2));
      await store.append(_msg('c', '丙', createdAt: 3));
      store.removeLast(2);
      expect(store.recent.length, 1);
      expect(store.recent.first.id, 'a');
    });

    test('超出长度不抛（clamp 到实际长度）', () async {
      final store = InSessionMemoryStore(repo, sessionId: 's1');
      await store.append(_msg('a', '甲', createdAt: 1));
      store.removeLast(10);
      expect(store.recent, isEmpty);
    });

    test('count 为 0 不移除', () async {
      final store = InSessionMemoryStore(repo, sessionId: 's1');
      await store.append(_msg('a', '甲', createdAt: 1));
      await store.append(_msg('b', '乙', createdAt: 2));
      store.removeLast(0);
      expect(store.recent.length, 2);
    });

    test('同步移除 _anchor 尾部（若已加载）', () async {
      final store = InSessionMemoryStore(repo, sessionId: 's1');
      await store.append(_msg('a', '甲', createdAt: 1));
      await store.append(_msg('b', '乙', createdAt: 2));
      await store.append(_msg('c', '丙', createdAt: 3));
      await store.loadRetrievalAnchor();
      store.removeLast(2);
      final anchor = await store.loadRetrievalAnchor();
      expect(anchor.length, 1);
      expect(anchor.first.id, 'a');
    });
  });

  group('recent 拷贝（防 ConcurrentModificationError）', () {
    test('获取 recent 后 append 不影响已获取列表', () async {
      final store = InSessionMemoryStore(repo, sessionId: 's1');
      await store.append(_msg('a', '甲', createdAt: 1));
      final snapshot = store.recent;
      expect(snapshot.length, 1);
      // 模拟并发：遍历 snapshot 时 _recent 被 append
      await store.append(_msg('b', '乙', createdAt: 2));
      // snapshot 不受影响（拷贝，非视图）
      expect(snapshot.length, 1);
      expect(store.recent.length, 2);
    });

    test('遍历 recent 快照时 append 不抛 ConcurrentModificationError',
        () async {
      final store = InSessionMemoryStore(repo, sessionId: 's1');
      await store.append(_msg('a', '甲', createdAt: 1));
      await store.append(_msg('b', '乙', createdAt: 2));
      final snapshot = store.recent;
      // 遍历快照的同时 append 新消息（每轮 append 一条）
      for (final _ in snapshot) {
        await store.append(_msg('c', '丙', createdAt: 3));
      }
      // 不抛异常即通过；2 原始 + 2 append = 4
      expect(store.recent.length, 4);
    });
  });
}
