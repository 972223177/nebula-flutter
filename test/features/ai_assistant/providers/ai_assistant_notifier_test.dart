import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:llamadart/llamadart.dart';
import 'package:nebula_flutter/core/services/llm/llm_engine_channel.dart';
import 'package:nebula_flutter/core/services/llm/llm_providers.dart';
import 'package:nebula_flutter/core/services/llm/model_manager.dart';
import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/core/services/local/database_provider.dart';
import 'package:nebula_flutter/core/services/platform_capability/platform_capability_detector.dart';
import 'package:nebula_flutter/core/utils/providers.dart';
import 'package:nebula_flutter/features/ai_assistant/data/models/ai_chat_state.dart';
import 'package:nebula_flutter/features/ai_assistant/data/models/ai_message.dart';
import 'package:nebula_flutter/features/ai_assistant/data/repositories/ai_chat_history_repo.dart';
import 'package:nebula_flutter/features/ai_assistant/data/repositories/character_role_repo.dart';
import 'package:nebula_flutter/features/ai_assistant/providers/ai_assistant_notifier.dart';
import 'package:nebula_flutter/features/ai_assistant/providers/ai_assistant_partial_text_provider.dart';
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart'
    show tokenManagerProvider;
import 'package:nebula_flutter/features/model_management/data/repositories/model_storage_repository.dart';
import 'package:nebula_flutter/core/services/auth/token_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 隔离测试用的假 TokenManager：固定返回 uid=100（与 chat_notifier_test 同构）。
class _FakeTokenManager implements TokenManager {
  @override
  int? getCurrentUserId() => 0;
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

// ── Fakes（不引入 mockito，手动 Fake） ──

class FakeLlmEngineChannel extends LlmEngineChannel {
  @override
  bool get isReady => true;
}

class FakeDetector extends PlatformCapabilityDetector {
  @override
  Future<int> getAvailableMemoryBytes() async => 8 * 1024 * 1024 * 1024;
}

/// 可控 generate 的 Fake ModelManager。
///
/// - [autoClose] true → add 若干 chunk 后延迟关闭（模拟「推理自然结束」）；
/// - [autoClose] false → 流保持打开（模拟「推理进行中」，等待外部 cancel）；
/// - [cancelCalled] 记录 [cancelChat] 是否被调用（验证 B 核心：中断真正打断流）；
/// - [generateStreamCalls] 记录推理发起次数（验证并发 send 互斥）。
class FakeModelManager extends ModelManager {
  FakeModelManager()
      : super(
          FakeLlmEngineChannel(),
          FakeLlmEngineChannel(),
          FakeDetector(),
          ModelStorageRepository(),
        );

  final ValueNotifier<ModelLoadStatus> _st =
      ValueNotifier<ModelLoadStatus>(const ModelLoadStatusReady());
  @override
  ValueNotifier<ModelLoadStatus> get status => _st;
  @override
  bool get isReady => true;
  @override
  String? get loadedModelId => 'minicpm5';

  int generateStreamCalls = 0;
  bool cancelCalled = false;
  bool autoClose = true;
  StreamController<String>? _controller;

  @override
  Stream<String> generateStream(
    List<LlamaChatMessage> history, {
    int maxTokens = 256,
    double temp = 0.4,
    double penalty = 1.1,
    bool enableThinking = false,
    String? grammar,
  }) {
    generateStreamCalls++;
    // 在 listener 注册（即 _runInference 的 await for 建立）之后再投 chunk，
    // 否则 add 发生在 listen 之前，chunk 会丢失，partial 永远为空。
    final ctrl = StreamController<String>();
    ctrl.onListen = () {
      ctrl.add('你好');
      ctrl.add('，世界');
      if (autoClose) {
        Future.delayed(const Duration(milliseconds: 10), () {
          if (!ctrl.isClosed) ctrl.close();
        });
      }
    };
    _controller = ctrl;
    return ctrl.stream;
  }

  @override
  void cancelChat() {
    cancelCalled = true;
    _controller?.close();
    _controller = null;
  }

  @override
  void dispose() {}
}

AiChatHistoryRepo _repo(ProviderContainer c) =>
    AiChatHistoryRepo(c.read(aiAssistantMessagesDaoProvider), '0');

void main() {
  late ProviderContainer container;
  late SharedPreferences prefs;
  late FakeModelManager fakeManager;
  late ProviderSubscription<AiAssistantNotifier> sub;
  late ProviderSubscription<String> partialSub;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  setUp(() {
    fakeManager = FakeModelManager();
    final db = AppDatabase(NativeDatabase.memory());
    container = ProviderContainer(overrides: [
      modelManagerProvider.overrideWithValue(fakeManager),
      aiAssistantMessagesDaoProvider
          .overrideWithValue(db.aiAssistantMessagesDao),
      sharedPreferencesProvider.overrideWithValue(prefs),
      tokenManagerProvider.overrideWithValue(_FakeTokenManager()),
    ]);
    // 保持 autoDispose notifier 活跃：必须 listen .notifier 子 provider。
    // 若只 listen 父 value provider，.notifier 子 provider 在一次 read 后会被
    // autoDispose 回收，导致 fire-and-forget 测试中 notifier 被误 dispose。
    sub = container.listen(aiAssistantNotifierProvider.notifier, (_, _) {});
    // 模拟 UI 行为：UI 用 watch 持续持有 partial provider，使其不被 autoDispose 回收。
    // 否则 _runInference 两次 chunk 写入之间 partial 会被回收重置为 ''，
    // 导致 stop/selectCharacter 读取 partial 时拿到空串而漏存。
    partialSub =
        container.listen(aiAssistantPartialTextProvider, (_, _) {});
  });

  tearDown(() {
    partialSub.close();
    sub.close();
    container.dispose();
  });

  /// 等待 build 后的 `_init` microtask 完成（state 离开 AiRestoring）。
  Future<void> waitReady(ProviderContainer c) async {
    for (var i = 0; i < 200; i++) {
      if (c.read(aiAssistantNotifierProvider) is! AiRestoring) return;
      await Future.delayed(Duration.zero);
    }
  }

  /// 等待进入生成态（固定延时，让临界区 A + 首个流式 chunk 完成）。
  /// 不用轮询 read：fire-and-forget 期间轮询 c.read 会触发 autoDispose
  /// 在推理尚未结束时回收 notifier，导致后续 sendMessage 遇到已 disposed 的 lock。
  Future<void> waitGenerating(ProviderContainer c) async {
    await Future.delayed(const Duration(milliseconds: 50));
  }

  group('AiAssistantNotifier 锁重构（B）', () {
    test('正常 sendMessage 应落库一条 assistant 消息且不调用 cancel', () async {
      final notifier = sub.read();
      await waitReady(container);

      await notifier.sendMessage('你好');

      // B 之前：整个流程持锁，cancel 不可达；正常完成路径同样不应 cancel。
      expect(fakeManager.cancelCalled, isFalse);
      expect(container.read(aiAssistantNotifierProvider), isA<AiReady>());
      final msgs = await _repo(container).loadAll();
      final assistants = msgs.where((m) => m.role == AiMessageRole.assistant);
      expect(assistants.length, 1);
      expect(assistants.first.content, '你好，世界');
    });

    test('生成中 stopGeneration 应真正 cancel 且不重复落库', () async {
      fakeManager.autoClose = false;
      final notifier = sub.read();
      await waitReady(container);

      final sendFut = notifier.sendMessage('你好');
      await waitGenerating(container);
      await notifier.stopGeneration();
      await sendFut;

      // B 核心：stop 在锁外立即 cancelChat，真正打断进行中的推理流。
      expect(fakeManager.cancelCalled, isTrue);
      expect(container.read(aiAssistantNotifierProvider), isA<AiReady>());
      final msgs = await _repo(container).loadAll();
      final assistants = msgs.where((m) => m.role == AiMessageRole.assistant);
      expect(assistants.length, 1); // 不重复（中断落库一次，收尾临界区跳过）
      expect(assistants.first.content, '你好，世界'); // 纯 partial，无中断标注
    });

    test('生成中 selectCharacter 应保存 partial（M6 修复）且不丢失', () async {
      fakeManager.autoClose = false;
      final notifier = sub.read();
      await waitReady(container);

      final sendFut = notifier.sendMessage('你好');
      await waitGenerating(container);

      final cool =
          CharacterRoleRepo.builtins.firstWhere((r) => r.id == 'builtin_cool');
      await notifier.selectCharacter(cool);
      await sendFut;

      expect(fakeManager.cancelCalled, isTrue);
      final msgs = await _repo(container).loadAll();
      final assistants = msgs.where((m) => m.role == AiMessageRole.assistant);
      expect(assistants.length, 1); // 不重复
      expect(assistants.first.content, contains('你好，世界'));
      expect(
        assistants.first.content,
        contains('[已切换角色，回复中断]'),
      ); // M6：partial 未丢失
    });

    test('生成中 clearHistory 应 cancel 并丢弃 partial（历史清空）', () async {
      fakeManager.autoClose = false;
      final notifier = sub.read();
      await waitReady(container);

      final sendFut = notifier.sendMessage('你好');
      await waitGenerating(container);

      await notifier.clearHistory();
      await sendFut;

      expect(fakeManager.cancelCalled, isTrue);
      expect(container.read(aiAssistantNotifierProvider), isA<AiWelcome>());
      final msgs = await _repo(container).loadAll();
      // 用户消息被 clear 移除，partial 按清空语义丢弃
      expect(msgs.isEmpty, isTrue);
    });

    test('并发 sendMessage：第二个被生成态挡住，仅一次推理', () async {
      fakeManager.autoClose = true;
      final notifier = sub.read();
      await waitReady(container);

      final f1 = notifier.sendMessage('第一条');
      final f2 = notifier.sendMessage('第二条');
      await Future.wait([f1, f2]);

      // 第二个 send 进入临界区 A 时已是 AiGenerating，应被挡住
      expect(fakeManager.generateStreamCalls, 1);
      expect(container.read(aiAssistantNotifierProvider), isA<AiReady>());
    });

    test('生成中 regenerate 应取消当前生成并从最后用户消息重发（不卡死）',
        () async {
      fakeManager.autoClose = false;
      final notifier = sub.read();
      await waitReady(container);

      final sendFut = notifier.sendMessage('你好');
      await waitGenerating(container);
      // 允许重发的生成自然结束（默认 autoClose）
      fakeManager.autoClose = true;
      await notifier.regenerate();
      await sendFut;

      // 防御性中断：regenerate 取消在途推理
      expect(fakeManager.cancelCalled, isTrue);
      expect(container.read(aiAssistantNotifierProvider), isA<AiReady>());
      final msgs = await _repo(container).loadAll();
      final assistants = msgs.where((m) => m.role == AiMessageRole.assistant);
      // 中断的代际未落库，重发成功落库一条
      expect(assistants.length, 1);
      expect(assistants.first.content, '你好，世界');
      // 语义修复：regenerate 不应产生两条重复 user 消息（仅重发最后一条 user）
      final users = msgs.where((m) => m.role == AiMessageRole.user);
      expect(users.length, 1);
      expect(users.first.content, '你好');
    });

    test('生成中 deleteMessage 应取消并丢弃 partial（删除目标消息）', () async {
      fakeManager.autoClose = false;
      final notifier = sub.read();
      await waitReady(container);

      final sendFut = notifier.sendMessage('你好');
      await waitGenerating(container);

      final msgsBefore = await _repo(container).loadAll();
      final userId =
          msgsBefore.firstWhere((m) => m.role == AiMessageRole.user).id;
      await notifier.deleteMessage(userId);
      await sendFut;

      // 防御性中断：deleteMessage 取消在途推理并丢弃 partial
      expect(fakeManager.cancelCalled, isTrue);
      expect(container.read(aiAssistantNotifierProvider), isA<AiWelcome>());
      final msgs = await _repo(container).loadAll();
      // 用户消息被删，partial 按中断语义丢弃
      expect(msgs.isEmpty, isTrue);
    });

    test('生成中 deleteMessage 删除不存在 id 应取消且不卡在生成态', () async {
      fakeManager.autoClose = false;
      final notifier = sub.read();
      await waitReady(container);

      final sendFut = notifier.sendMessage('你好');
      await waitGenerating(container);

      await notifier.deleteMessage('不存在的id');
      await sendFut;

      // 防御性中断：deleteMessage 取消在途推理
      expect(fakeManager.cancelCalled, isTrue);
      // 对称修复：即便 id 不存在导致删除锁体提前 return，state 也不应卡在 AiGenerating
      expect(container.read(aiAssistantNotifierProvider), isA<AiReady>());
      final msgs = await _repo(container).loadAll();
      // 消息未被删除（id 不存在），保留全部
      final users = msgs.where((m) => m.role == AiMessageRole.user);
      expect(users.length, 1);
    });
  });

  group('deleteMessage 单条删除语义（C4）', () {
    test('deleteMessage 应单条删除目标消息并保留前后历史', () async {
      fakeManager.autoClose = true;
      final notifier = sub.read();
      await waitReady(container);

      await notifier.sendMessage('第一条');
      final afterFirst = await _repo(container).loadAll();
      final a1Id = afterFirst
          .firstWhere((m) => m.role == AiMessageRole.assistant)
          .id;

      await notifier.sendMessage('第二条');
      final before = await _repo(container).loadAll();
      // [u1, a1, u2, a2]
      expect(before.where((m) => m.role == AiMessageRole.assistant).length, 2);

      // 非生成态：直接进入删除锁体做单条删除
      await notifier.deleteMessage(a1Id);

      final after = await _repo(container).loadAll();
      // C4 修复：仅删 a1，其余 u1/u2/a2 保留（不再截断其后消息）。
      final assistants = after.where((m) => m.role == AiMessageRole.assistant);
      expect(assistants.length, 1);
      expect(assistants.first.id, isNot(a1Id));
      expect(after.where((m) => m.role == AiMessageRole.user).length, 2);
      expect(container.read(aiAssistantNotifierProvider), isA<AiReady>());
    });

    test('deleteMessage 不应删除 system 摘要行', () async {
      final notifier = sub.read();
      await waitReady(container);

      await notifier.sendMessage('你好');
      final repo = _repo(container);
      // 模拟上下文压缩产物：在列表最前注入一条 system 摘要行。
      final systemMsg =
          AiMessage.create(role: AiMessageRole.system, content: '前文摘要');
      final existing = await repo.loadAll();
      await repo.saveAll([systemMsg, ...existing]);

      await notifier.deleteMessage(systemMsg.id);

      final after = await repo.loadAll();
      // C4 保护：system 行绝不可被删除，删除它会使上下文连续性断裂。
      expect(after.any((m) => m.id == systemMsg.id), isTrue);
      expect(
        after.firstWhere((m) => m.role == AiMessageRole.system).id,
        systemMsg.id,
      );
    });
  });

  group('推荐问题回退（R1）', () {
    test('未知角色 id 应 回退到 builtin_default 的推荐问题（3 条）', () {
      expect(
        suggestedQuestionsFor('unknown_role_xyz'),
        ['今天天气怎么样？', '给我讲个笑话', '推荐一部电影吧'],
        reason: 'R1：未知 id 回退到 builtin_default，而非旧的单条硬编码',
      );
    });

    test('已知角色 id 应 命中 _suggestedQuestions 对应条目', () {
      expect(
        suggestedQuestionsFor('builtin_gentle'),
        ['最近很焦虑', '给我推荐一本书吧'],
        reason: 'R1：已知 id 命中对应条目',
      );
    });

    test('builtin_default 自身应 返回其默认三条', () {
      expect(
        suggestedQuestionsFor('builtin_default'),
        ['今天天气怎么样？', '给我讲个笑话', '推荐一部电影吧'],
      );
    });
  });
}
