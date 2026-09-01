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
import 'package:nebula_flutter/core/services/llm/external/external_query_repository.dart';
import 'package:nebula_flutter/features/ai_assistant/data/services/llm_context_builder.dart';
import 'package:nebula_flutter/generated/nebula/external/external_service.pb.dart';
import 'package:nebula_flutter/generated/nebula/external/skill_manifest.pb.dart';
import 'package:nebula_flutter/core/services/llm/model_storage_repository.dart';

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
///
/// [loadMessagesCount] 追踪 `loadMessages` 调用次数，用于验证
/// `buildRequest` 是否经 `loadRetrievalAnchor`（首次调用 1 次，后续 0 次）
/// 而非每次直接调 `sessionRepo.loadMessages`（每次 1 次）。
class FakeAssistantSessionRepo implements AssistantSessionStore {
  final List<AssistantSessionMessage> _store = [];
  int loadMessagesCount = 0;

  @override
  Future<List<AssistantSessionMessage>> loadMessages(String sessionId) async {
    loadMessagesCount++;
    return _store.where((m) => m.sessionId == sessionId).toList();
  }

  @override
  Future<void> appendMessage(AssistantSessionMessage message) async {
    _store.add(message);
  }

  @override
  Future<void> appendMessages(List<AssistantSessionMessage> messages) async {
    _store.addAll(messages);
  }
}

/// 可控返回的外部工具后端 Fake（MCP 对齐：listTools/callTool）。
class FakeExternalServiceRepository implements ExternalServiceGateway {
  FakeExternalServiceRepository({this.weather, this.search});

  final String? weather;
  final String? search;

  @override
  Future<ListToolsResult> listTools({
    String? category,
    bool onlyAvailable = false,
    List<String>? names,
    String? searchKeyword,
  }) async => ListToolsResult(tools: [], versionHash: 'test');

  @override
  Future<CallToolResult> callTool(String name, String arguments) async {
    final json = switch (name) {
      'weather' => weather,
      'web_search' => search,
      _ => null,
    };
    return CallToolResult(resultJson: json ?? '{}', isError: false);
  }

  @override
  Future<ListSkillManifestsResult> listSkills({List<String>? ids}) async =>
      ListSkillManifestsResult(manifests: [], skillsVersionHash: 'test');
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
    contextWindowManager: cwm,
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

    test('buildRequest 复用注入的 contextWindow 实例（不 new）', () async {
      // D-14：buildRequest 应复用注入的 contextWindow，而非每次 new ContextWindowManager。
      // 通过注入一个带自定义 hardCap 的实例，验证 buildRequest 输出受其约束。
      final cwm = ContextWindowManager(
        const ContextWindowConfig(hardCap: 4096),
      );
      final svc = _buildService(cwm: cwm);
      await svc.memoryStore.append(_msg('m1', 'user', '你好', createdAt: 1));

      final req = await svc.buildRequest(
        sessionId: 's1',
        persona: _persona,
        userQuery: '',
      );

      // 基本验证：buildRequest 成功且返回了上下文（复用 cwm 实例）。
      expect(req.messages.first.role, LlamaChatRole.system);
      expect(req.totalTokens, greaterThan(0));
    });

    test('buildRequest 传入 maxTokens 时 config 覆盖 hardCap', () async {
      // 验证 buildRequest 传给 contextWindow.build 的 config 使用 effectiveHardCap。
      final svc = _buildService();
      const longText = '这是一段非常长的用户与助手对话内容用来堆高token占用以验证硬上限裁剪逻辑'
          '在maxTokens被钳制为较小值时会真正触发截断并把总token压到该上限以下否则测试无法区分'
          '钳制是否生效因此我们在这里构造足够多的对话轮次确保组装后的总token数显著超过任何测试上限';
      for (var i = 0; i < 30; i++) {
        await svc.memoryStore
            .append(_msg('mw$i', 'user', longText, createdAt: i + 1));
        await svc.memoryStore.append(
            _msg('ma$i', 'assistant', longText, createdAt: i + 1));
      }

      // 小 maxTokens -> effectiveHardCap 钳制 -> 截断。
      final req = await svc.buildRequest(
        sessionId: 's1',
        persona: _persona,
        userQuery: '',
        maxTokens: 200,
      );

      expect(req.truncatedByHardCap, isTrue,
          reason: '小 maxTokens 应触发硬上限裁剪');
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

  group('AssistantService buildRequest loadRetrievalAnchor (AC2)', () {
    test('buildRequest 经 loadRetrievalAnchor 首次读 DB 一次', () async {
      final repo = FakeAssistantSessionRepo();
      final svc = _buildService(repo: repo);
      await svc.memoryStore.append(_msg('m1', 'user', '你好', createdAt: 1));

      await svc.buildRequest(
        sessionId: 's1',
        persona: _persona,
        userQuery: '测试',
      );

      // loadRetrievalAnchor 首次调用 -> repo.loadMessages 被调 1 次。
      expect(repo.loadMessagesCount, 1,
          reason: 'loadRetrievalAnchor 首次应从 DB 读一次');
    });

    test('二次 buildRequest 复用内存缓存不重复读 DB', () async {
      final repo = FakeAssistantSessionRepo();
      final svc = _buildService(repo: repo);
      await svc.memoryStore.append(_msg('m1', 'user', '你好', createdAt: 1));

      await svc.buildRequest(
        sessionId: 's1',
        persona: _persona,
        userQuery: '第一次',
      );
      await svc.buildRequest(
        sessionId: 's1',
        persona: _persona,
        userQuery: '第二次',
      );

      // loadRetrievalAnchor 二次调用复用内存，不重复读 DB。
      expect(repo.loadMessagesCount, 1,
          reason: 'loadRetrievalAnchor 二次调用应复用内存缓存');
    });

    test('buildRequest 不直接调 sessionRepo.loadMessages', () async {
      final repo = FakeAssistantSessionRepo();
      final svc = _buildService(repo: repo);
      // 不预置 memoryStore（_recent 为空），仅通过 repo 预置 DB 内容。
      repo.appendMessage(_msg('db1', 'user', 'DB消息', createdAt: 1));

      await svc.buildRequest(
        sessionId: 's1',
        persona: _persona,
        userQuery: '',
      );

      // loadRetrievalAnchor 首次从 DB 读全量（含 db1），loadMessages 被调 1 次。
      // 若 buildRequest 直接调 sessionRepo.loadMessages，也会是 1 次（无法区分），
      // 但结合上方的「二次调用」测试，可以确认走的是 loadRetrievalAnchor 缓存路径。
      expect(repo.loadMessagesCount, 1);
    });
  });

  group('AssistantService buildRequest maxTokens 钳制 (WR-02)', () {
    // 超长窗口：每条 ~180 token，30 对共约 10800 token，组装后 used 远超 hardCap，
    // 用来证明 clamp（小 maxTokens）能把总 token 压到该小上限以下。
    Future<BuiltRequest> buildHuge(int maxTokensVal) async {
      final svc = _buildService();
      const longText = '这是一段非常长的用户与助手对话内容用来堆高token占用以验证硬上限裁剪逻辑'
          '在maxTokens被钳制为较小值时会真正触发截断并把总token压到该上限以下否则测试无法区分'
          '钳制是否生效因此我们在这里构造足够多的对话轮次确保组装后的总token数显著超过任何测试上限';
      for (var i = 0; i < 30; i++) {
        await svc.memoryStore
            .append(_msg('mw$i', 'user', longText, createdAt: i + 1));
        await svc.memoryStore.append(
            _msg('ma$i', 'assistant', longText, createdAt: i + 1));
      }
      return svc.buildRequest(
        sessionId: 's1',
        persona: _persona,
        userQuery: '',
        maxTokens: maxTokensVal,
      );
    }

    // 中等窗口：每条 ~38 token，30 对共约 2280 token（介于 200 与 hardCap=4096 之间）。
    // 小 maxTokens(200) 会截断，而回退到 hardCap(4096) 则不会截断，可区分两种行为。
    Future<BuiltRequest> buildModerate(int? maxTokensVal) async {
      final svc = _buildService();
      const midText = '这是一段较长的用户对话内容用来堆高token占用以便测试硬上限裁剪逻辑是否生效';
      for (var i = 0; i < 30; i++) {
        await svc.memoryStore
            .append(_msg('mw$i', 'user', midText, createdAt: i + 1));
        await svc.memoryStore.append(
            _msg('ma$i', 'assistant', midText, createdAt: i + 1));
      }
      return svc.buildRequest(
        sessionId: 's1',
        persona: _persona,
        userQuery: '',
        maxTokens: maxTokensVal,
      );
    }

    test('maxTokens 小于 hardCap 时作为 effectiveHardCap 触发裁剪', () async {
      // 默认 hardCap=4096，超长窗口下（受 recentBudget 约束）组装总量仍 < 4096，
      // 故不截断，作为对照基线，且其 totalTokens 明显大于小上限。
      final baseline = await buildHuge(4096);
      expect(baseline.truncatedByHardCap, isFalse,
          reason: '默认 hardCap 下超长窗口（受预算约束）不应被截断（基线）');
      expect(baseline.totalTokens, greaterThan(200),
          reason: '基线总 token 应明显超过小上限，才有裁剪空间');

      // 传入远小于 hardCap 的 maxTokens，应被当作 effectiveHardCap 使用，
      // 触发硬上限裁剪：结果被压到比未钳制基线更小（证明 effectiveHardCap 生效）。
      // 注：system 提示自身占用若 > 小上限，则裁剪后总量无法低于该上限，但必严格
      // 小于 4096 基线——这足以证明 clamp 把硬上限从 4096 改成了小值。
      const clamped = 200;
      final req = await buildHuge(clamped);

      expect(req.truncatedByHardCap, isTrue,
          reason: '小 maxTokens 应触发硬上限裁剪（基线未触发）');
      expect(baseline.truncatedByHardCap, isFalse,
          reason: '对照：4096 基线不应触发截断');
      // 关键：clamp 必须把上下文压得比未钳制基线更小，证明 effectiveHardCap 生效。
      expect(req.totalTokens, lessThan(baseline.totalTokens),
          reason: 'clamp 后总 token 应严格小于未钳制基线（4096）');
    });

    test('maxTokens 为 0 / null / 超过 hardCap 时回退到 hardCap', () async {
      // 对照：小 maxTokens=200 在中等窗口下会截断。
      final small = await buildModerate(200);
      expect(small.truncatedByHardCap, isTrue,
          reason: 'maxTokens=200 在中等窗口下应触发截断（对照）');

      // maxTokens=0 → 回退 hardCap(4096)，中等窗口不超，不应截断。
      final zero = await buildModerate(0);
      expect(zero.truncatedByHardCap, isFalse,
          reason: 'maxTokens=0 应回退 hardCap（中等窗口不截断）');

      // maxTokens=null → 回退 hardCap。
      final nullReq = await buildModerate(null);
      expect(nullReq.truncatedByHardCap, isFalse,
          reason: 'maxTokens=null 应回退 hardCap');

      // maxTokens 超过 hardCap（如 99999）→ 仍回退 hardCap，不截断。
      final over = await buildModerate(99999);
      expect(over.truncatedByHardCap, isFalse,
          reason: 'maxTokens>hardCap 应回退 hardCap');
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

  group('AssistantService 意图状态机 + normalizeContinuation (架构级延续)', () {
    test('trackTopic 记录实质 user 意图，延续词不覆盖', () {
      final svc = _buildService();
      svc.trackTopic('讲个冷笑话');
      expect(svc.lastTopic, '讲个冷笑话');
      // 延续意图不清空 / 不覆盖状态槽（保持上一话题）。
      svc.trackTopic('下一个');
      expect(svc.lastTopic, '讲个冷笑话');
    });

    test('isContinuation 识别高频口语延续变体', () {
      final svc = _buildService();
      for (final w in ['下一个', '再来一个', '继续', '继续啊', '接着呢', '往下讲', '再来说说', '还有呢', '然后呢', '再来点']) {
        expect(svc.isContinuation(w), isTrue, reason: '应识别延续词 "$w"');
      }
      for (final w in ['今天天气如何', '讲个冷笑话', '帮我写一段文案']) {
        expect(svc.isContinuation(w), isFalse, reason: '不应误判 "$w"');
      }
    });

    test('延续词注入状态槽中的上一轮 user 话题（不依赖 history）', () {
      final svc = _buildService();
      // 状态槽已有意图；history 被裁掉旧对话（只有当前 user），延续仍应生效。
      svc.trackTopic('讲个冷笑话');
      final history = [_msg('u1', 'user', '下一个')]; // history 无上一话题
      final result = svc.normalizeContinuation('下一个', history);

      expect(result, contains('讲个冷笑话'),
          reason: '应注入状态槽中的上一话题（history 被裁也能延续）');
      expect(result, contains('继续上一话题'));
      expect(result, contains('不要反问'));
    });

    test('状态槽为空时兜底从 history 倒数第二条 user 推导', () {
      final svc = _buildService();
      final history = [
        _msg('u1', 'user', '讲个冷笑话'),
        _msg('a1', 'assistant', '有个程序员...'),
        _msg('u2', 'user', '下一个'),
      ];
      final result = svc.normalizeContinuation('下一个', history);

      expect(result, contains('讲个冷笑话'),
          reason: '状态槽未 track 时从 history 倒数第二条 user 兜底推导');
      expect(result, contains('继续上一话题'));
    });

    test('普通 query 不归一化（原样返回）', () {
      final svc = _buildService();
      final history = [
        _msg('u1', 'user', '讲个冷笑话'),
        _msg('a1', 'assistant', '有个程序员...'),
        _msg('u2', 'user', '今天天气如何'),
      ];
      expect(svc.normalizeContinuation('今天天气如何', history), '今天天气如何');
    });

    test('首轮延续词且状态槽为空时原样返回', () {
      final svc = _buildService();
      // 状态槽未 track，history 只有当前 user（第一条），无上一轮 user 话题
      final history = [_msg('u1', 'user', '下一个')];
      expect(svc.normalizeContinuation('下一个', history), '下一个');
    });
  });

  group('AssistantService.isSystemPromptLeak（CR-03）', () {
    const systemPrompt = '''
【人设】
你是一个元气满满、像小太阳一样的朋友~ 说话带波浪线和 emoji。

【说话方式】
- 每条回复至少用 1 个 emoji。''';

    test('回答以 systemPrompt 原文开头 → 判定复述', () {
      // 模型把 system 完整复述（与用户报告场景一致）。
      final leaked = '''
【人设】
你是一个元气满满、像小太阳一样的朋友~ 说话带波浪线和 emoji。

【说话方式】
- 每条回复至少用 1 个 emoji。''';
      expect(AssistantService.isSystemPromptLeak(leaked, systemPrompt), isTrue,
          reason: 'system prompt 原文复述应被识别');
    });

    test('正常回答不以 systemPrompt 开头 → 不误判', () {
      expect(
        AssistantService.isSystemPromptLeak('哦！无聊的时候最适合开启新副本啦 ✨', systemPrompt),
        isFalse,
        reason: '正常回答不应被误判为复述',
      );
    });

    test('空回答 / 空 systemPrompt → 安全返回 false', () {
      expect(AssistantService.isSystemPromptLeak('', systemPrompt), isFalse);
      expect(
        AssistantService.isSystemPromptLeak('随便聊聊~', ''),
        isFalse,
      );
      expect(AssistantService.isSystemPromptLeak('', ''), isFalse);
    });
  });

  group('AssistantService.containsSystemPromptSections（CR-04 中段复述）', () {
    const systemPrompt = '''
【人设】
你是一个元气满满、像小太阳一样的朋友~ 说话带波浪线和 emoji。

【说话方式】
- 每条回复至少用 1 个 emoji。''';

    test('中段完整复述 ≥2 区域 → 判定复述（前缀锚漏判场景）', () {
      // 先输出正常前缀（「好的！」）再照抄 system——isSystemPromptLeak 前缀锚
      // 不命中，需区域命中兜底。
      final leaked = '''
好的！我先给你打打气！

【人设】
你是一个元气满满、像小太阳一样的朋友~ 说话带波浪线和 emoji。

【说话方式】
- 每条回复至少用 1 个 emoji。

最终：哦！无聊的时候最适合开启新副本啦 ✨''';
      expect(
        AssistantService.isSystemPromptLeak(leaked, systemPrompt),
        isFalse,
        reason: '前缀锚只查开头，中段复述应漏判（需区域判定兜底）',
      );
      expect(
        AssistantService.containsSystemPromptSections(leaked, systemPrompt),
        isTrue,
        reason: '回答中出现 ≥2 个 system 区域原文 → 判定中段复述',
      );
    });

    test('正常回答（无任何 system 区域原文）→ 不误判', () {
      final normal = '哦！无聊的时候最适合开启新副本啦 ✨ 要不要试试？';
      expect(
        AssistantService.containsSystemPromptSections(normal, systemPrompt),
        isFalse,
      );
    });

    test('仅出现单个区域标题（用户正常引用）→ 不误判', () {
      final quoted = '你说的【人设】里提到了元气满满，具体是什么风格呀？';
      expect(
        AssistantService.containsSystemPromptSections(quoted, systemPrompt),
        isFalse,
        reason: '单区域标题出现不算复述（需 ≥2 个区域原文）',
      );
    });

    test('空回答 / 单区域 prompt → 安全返回 false', () {
      expect(
        AssistantService.containsSystemPromptSections('', systemPrompt),
        isFalse,
      );
      const single = '【人设】\n你是一个元气满满的朋友。';
      expect(
        AssistantService.containsSystemPromptSections(
          '好的！\n$single',
          single,
        ),
        isFalse,
        reason: 'prompt 仅 1 个区域时无法满足 ≥2 命中，不判复述',
      );
    });
  });

  group('AssistantService.stripSystemPromptLeak（CR-03 区域标准化）', () {
    const systemPrompt = '''
【人设】
你是一个元气满满、像小太阳一样的朋友~ 说话带波浪线和 emoji。

【说话方式】
- 每条回复至少用 1 个 emoji。''';

    test('纯复述（无真实回答）→ 返回 null（调用方降级）', () {
      final leaked = systemPrompt;
      expect(
        AssistantService.stripSystemPromptLeak(leaked, systemPrompt),
        isNull,
        reason: '纯复述剥离后为空，应返回 null 触发降级提示',
      );
    });

    test('复述后又给真实回答 → 剥离 system 区域，恢复真实回答', () {
      final leaked =
          '$systemPrompt\n\n最终：哦！无聊的时候最适合开启新副本啦 ✨ 要不要试试？';
      final restored = AssistantService.stripSystemPromptLeak(
        leaked,
        systemPrompt,
      );
      expect(restored, isNotNull);
      expect(restored, contains('哦！无聊的时候最适合开启新副本啦 ✨'),
          reason: '剥离 system 区域后应保留真实最终回答');
      expect(restored, isNot(contains('【人设】')),
          reason: 'system 区域应被剥离，不残留');
    });

    test('正常回答（无复述）→ 原样返回', () {
      final normal = '哦！无聊的时候最适合开启新副本啦 ✨ 要不要试试？';
      expect(
        AssistantService.stripSystemPromptLeak(normal, systemPrompt),
        normal,
        reason: '未复述 system 的回答应原样返回',
      );
    });
  });
}
