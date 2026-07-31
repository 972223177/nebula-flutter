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
}
