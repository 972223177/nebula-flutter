import 'package:flutter_test/flutter_test.dart';
import 'package:llamadart/llamadart.dart';

import 'package:nebula_flutter/core/services/llm/llm_engine_channel.dart';
import 'package:nebula_flutter/core/services/llm/model_info.dart';
import 'package:nebula_flutter/core/services/llm/model_manager.dart';
import 'package:nebula_flutter/core/services/llm/rag/context_window_manager.dart';
import 'package:nebula_flutter/core/services/llm/rag/retriever.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_model_controller.dart';
import 'package:nebula_flutter/core/services/platform_capability/platform_capability_detector.dart';
import 'package:nebula_flutter/features/ai_assistant/data/memory/in_session_memory_store.dart';
import 'package:nebula_flutter/features/ai_assistant/data/models/assistant_session_model.dart';
import 'package:nebula_flutter/features/ai_assistant/data/repositories/assistant_session_repo.dart';
import 'package:nebula_flutter/features/ai_assistant/data/services/assistant_service.dart';
import 'package:nebula_flutter/features/ai_assistant/data/services/external_service_repository.dart';
import 'package:nebula_flutter/features/ai_assistant/data/services/llm_context_builder.dart';
import 'package:nebula_flutter/features/model_management/data/repositories/model_storage_repository.dart';

/// embedding 槽可控的 Fake ModelManager（复用 retriever_test 模式）。
class FakeModelManager extends ModelManager {
  FakeModelManager({this.embedReady = false})
      : super(
          FakeLlmEngineChannel(),
          FakeLlmEngineChannel(),
          FakeDetector(),
          ModelStorageRepository(),
        );

  final bool embedReady;

  @override
  bool get embeddingIsReady => embedReady;
}

class FakeDetector extends PlatformCapabilityDetector {
  @override
  Future<int> getAvailableMemoryBytes() async => 8 * 1024 * 1024 * 1024;
}

class FakeLlmEngineChannel extends LlmEngineChannel {
  @override
  bool get isReady => false;
}

/// 只记录调用序、不加载真实模型的控制器（服务持有但不调用）。
class FakeLlmModelController implements LlmModelController {
  bool ready = true;

  @override
  Future<void> load(ModelInfo model,
      {required ModelSlot slot, int contextSize = 2048}) async {}

  @override
  void unload() {}

  @override
  void unloadSlot(ModelSlot slot) {}

  @override
  bool get isReady => ready;
}

/// 返回固定检索结果的 Fake 检索器（绕过 embedding，纯单测可控）。
class FakeRagRetriever extends RagRetriever {
  FakeRagRetriever([this.fixed = const []])
      : super(FakeModelManager(embedReady: false));

  final List<AssistantSessionMessage> fixed;

  @override
  Future<List<AssistantSessionMessage>> retrieve({
    required String query,
    required List<AssistantSessionMessage> candidates,
    int topK = 8,
  }) async {
    if (query.trim().isEmpty) return fixed.isEmpty ? const [] : fixed;
    return fixed.take(topK).toList();
  }
}

/// 内存版会话仓库（SSOT 落盘回放，供 Store / Service 测试）。
class FakeAssistantSessionRepo implements AssistantSessionStore {
  final List<AssistantSessionMessage> _store = [];

  @override
  Future<List<AssistantSessionMessage>> loadMessages(String sessionId) async =>
      _store.where((m) => m.sessionId == sessionId).toList();

  @override
  Future<void> appendMessage(AssistantSessionMessage message) async {
    _store.add(message);
  }

  @override
  Future<void> appendMessages(List<AssistantSessionMessage> messages) async {
    _store.addAll(messages);
  }
}

/// 可控返回的天气/搜索后端 Fake。
class FakeExternalServiceRepository implements ExternalServiceGateway {
  FakeExternalServiceRepository({this.weather, this.search});

  final String? weather;
  final String? search;

  @override
  Future<String?> queryWeather(String city) async => weather;

  @override
  Future<String?> webSearch(String query) async => search;
}

AssistantSessionMessage _msg(String id, String role, String content,
        {int createdAt = 0}) =>
    AssistantSessionMessage(
      id: id,
      userId: 'u1',
      sessionId: 's1',
      role: role == 'user'
          ? AssistantMessageRole.user
          : role == 'assistant'
              ? AssistantMessageRole.assistant
              : AssistantMessageRole.system,
      content: content,
      tokenCount: estimateTokens(content),
      createdAt: createdAt,
    );

const String _personaSys = '你是一个测试助手。';
const AssistantPersona _persona = AssistantPersona(
  id: 'p1',
  userId: 'u1',
  name: '测试助手',
  description: 'desc',
  systemPrompt: _personaSys,
  isBuiltin: true,
  createdAt: 0,
);

AssistantService _buildService({
  RagRetriever? retriever,
  ToolRegistry? tools,
  ExternalServiceGateway? external,
  AssistantSessionStore? repo,
  ContextWindowManager? cwm,
}) {
  final repo_ = repo ?? FakeAssistantSessionRepo();
  final memory = InSessionMemoryStore(repo_,
      sessionId: 's1', recentWindowSize: 20);
  return AssistantService(
    contextBuilder: const LlmContextBuilder(),
    retriever: retriever ?? FakeRagRetriever(),
    memoryStore: memory,
    modelManager: FakeLlmModelController(),
    sessionRepo: repo_,
    externalRepo: external ?? FakeExternalServiceRepository(),
    contextWindowManager: cwm,
    tools: tools,
  );
}

void main() {
  group('AssistantService buildRequest', () {
    test('应产出以 system 提示为首、recent 居后的上下文', () async {
      final svc = _buildService();
      // 预置易失窗口：一条用户 + 一条助手消息（createdAt 递增保证时间升序）。
      await svc.memoryStore.append(_msg('m1', 'user', '你好', createdAt: 1));
      await svc.memoryStore
          .append(_msg('m2', 'assistant', '你好，有什么可以帮你？', createdAt: 2));

      final req = await svc.buildRequest(
        sessionId: 's1',
        persona: _persona,
        userQuery: '天气',
      );

      expect(req.messages.first.role, LlamaChatRole.system);
      expect(req.messages.first.content, contains(_personaSys));
      // system + 2 条会话 = 3。
      expect(req.messages.length, 3);
      expect(req.messages[1].role, LlamaChatRole.user);
      expect(req.messages[2].role, LlamaChatRole.assistant);
      expect(req.totalTokens, greaterThan(0));
      expect(req.truncatedByHardCap, isFalse);
    });

    test('检索结果不应与易失窗口重复', () async {
      final retrieved = [
        _msg('r1', 'user', '历史问题A', createdAt: 10),
        _msg('r2', 'user', '历史问题B', createdAt: 11),
      ];
      final svc = _buildService(retriever: FakeRagRetriever(retrieved));
      // 易失窗口含 r1，检索应被去重排除。
      await svc.memoryStore.append(_msg('r1', 'user', '历史问题A', createdAt: 10));

      final req = await svc.buildRequest(
        sessionId: 's1',
        persona: _persona,
        userQuery: '历史',
      );

      final contents = req.messages.map((m) => m.content).toList();
      // r1 已在窗口中，检索层不应再插入重复内容。
      expect(contents.where((c) => c == '历史问题A').length, 1);
      // r2 应出现在上下文中（作为检索片段）。
      expect(contents, contains('历史问题B'));
    });

    test('query 为空时检索器退化为空候选不报错', () async {
      final svc = _buildService();
      await svc.memoryStore.append(_msg('m1', 'user', '嗨'));

      final req = await svc.buildRequest(
        sessionId: 's1',
        persona: _persona,
        userQuery: '',
      );

      expect(req.messages.first.role, LlamaChatRole.system);
      expect(req.messages.length, 2); // system + 1 条
    });
  });

  group('AssistantService runTools', () {
    test('替换已注册工具的标记', () async {
      // 工具名按标记约定使用大写（[WEATHER:...]）。
      final tools = ToolRegistry([
        ExternalServiceTool(
            FakeExternalServiceRepository(weather: '北京 晴 25°C'), 'WEATHER'),
      ]);
      final svc = _buildService(tools: tools);

      final out = await svc.runTools('今天天气：[WEATHER:北京]');

      expect(out, contains('北京 晴 25°C'));
      expect(out, isNot(contains('[WEATHER:北京]')));
    });

    test('未注册工具保留标记并追加未注册提示', () async {
      // 仅注册 WEATHER，测试 UNKNOWN 应被识别为未注册。
      final tools = ToolRegistry([
        ExternalServiceTool(
            FakeExternalServiceRepository(weather: '晴'), 'WEATHER'),
      ]);
      final svc = _buildService(tools: tools);

      final out = await svc.runTools('测试 [UNKNOWN:foo]');

      expect(out, contains('[UNKNOWN:foo]'));
      expect(out, contains('工具未注册'));
    });

    test('默认构造即注册 weather/search 外部服务工具', () async {
      // WR-01：系统提示诱导的 [WEATHER:]/[SEARCH:] 标记必须能被解析回填，
      // 因此默认 AssistantService 应自带这两个工具（无需调用方显式传入）。
      final svc = _buildService();
      expect(svc.tools.names, containsAll(['WEATHER', 'SEARCH']));
    });

    test('显式传空工具表时未注册标记原样返回', () async {
      // 「无工具」语义现为「调用方显式传入空 ToolRegistry」；默认构造已注册
      // weather/search（见上），故此处需显式清空以测试未注册路径。
      final svc = _buildService(tools: ToolRegistry());
      const text = '普通回复 [WEATHER:北京]';
      expect(await svc.runTools(text), text);
    });

    test('多个工具标记依次回填', () async {
      final tools = ToolRegistry([
        ExternalServiceTool(
            FakeExternalServiceRepository(weather: '晴'), 'WEATHER'),
        ExternalServiceTool(
            FakeExternalServiceRepository(search: '结果X'), 'SEARCH'),
      ]);
      final svc = _buildService(tools: tools);

      final out = await svc.runTools('[WEATHER:北京] 和 [SEARCH:flutter]');

      expect(out, contains('晴'));
      expect(out, contains('结果X'));
    });
  });

  group('AssistantService 落盘', () {
    test('recordUserMessage 经 Store 单源落盘', () async {
      final repo = FakeAssistantSessionRepo();
      final svc = _buildService(repo: repo);

      final saved =
          await svc.recordUserMessage(message: _msg('u1', 'user', '新问题'));

      expect(saved.content, '新问题');
      final fromDb = await repo.loadMessages('s1');
      expect(fromDb.map((m) => m.content), contains('新问题'));
      // 易失窗口也含该消息。
      expect(svc.memoryStore.recent.map((m) => m.content), contains('新问题'));
    });

    test('recordAssistantMessage 带工具回填更新内容', () async {
      final svc = _buildService();
      final base = _msg('a1', 'assistant', '[WEATHER:北京]');
      final finalMsg = await svc.recordAssistantMessage(
          message: base, toolEnriched: '北京 晴');

      expect(finalMsg.content, '北京 晴');
    });
  });
}
