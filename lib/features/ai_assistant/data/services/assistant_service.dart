import 'dart:async' show StreamIterator;
import 'dart:convert' show jsonEncode;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:llamadart/llamadart.dart';
import 'package:nebula_flutter/core/services/llm/core/skill_context_deps.dart'
    show AgentTracer, CancellationToken;
import 'package:nebula_flutter/core/services/llm/function_calling/llm_tool_adapter.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/nebula_service.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/nebula_service_registry.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/nebula_tool_provider.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/tool_selector.dart';
import 'package:nebula_flutter/core/services/llm/model_manager.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/tool_definition.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/core/services/llm/rag/context_window_manager.dart';
import 'package:nebula_flutter/core/services/llm/rag/retriever.dart';
import 'package:nebula_flutter/core/services/llm/schema/grounding_checker.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';
import 'package:nebula_flutter/features/ai_assistant/data/memory/in_session_memory_store.dart';
import 'package:nebula_flutter/features/ai_assistant/data/models/assistant_session_model.dart';
import 'package:nebula_flutter/features/ai_assistant/data/repositories/assistant_session_repo.dart';
import 'package:nebula_flutter/features/ai_assistant/data/models/character_role.dart';
import 'package:nebula_flutter/features/ai_assistant/data/services/llm_context_builder.dart';
import 'package:nebula_flutter/features/ai_assistant/data/services/assistant_conversation_store.dart';

/// 单轮请求上下文构建结果。
class BuiltRequest {
  const BuiltRequest({
    required this.messages,
    required this.totalTokens,
    required this.truncatedByHardCap,
    this.layerTokens = const <String, int>{},
  });

  /// 传给 [ModelManager.generateStream] 的完整消息列表（含 system 提示）。
  final List<LlamaChatMessage> messages;

  /// 渲染后总 token（估算）。
  final int totalTokens;

  /// 是否触发 hardCap 兜底裁剪（最近对话被截断）。
  final bool truncatedByHardCap;

  /// 各预算层的 token 占用（调试 / 可观测）。
  final Map<String, int> layerTokens;
}

/// AI 助手编排服务（原 7c，Phase 7 / T9）。
///
/// 将 T7 会话持久化、T8 的三件套（RagRetriever / ContextWindowManager /
/// InSessionMemoryStore）与既有 LlmContextBuilder / ExternalServiceRepository
/// 串联，产出最终推理上下文，并预留 Agent 工具调用框架。
///
/// 设计为**依赖可注入**的纯编排层：不持有全局单例，便于单元测试用 Fake 替换
/// ModelManager / Repository。
class AssistantService {
  AssistantService({
    required this.contextBuilder,
    required this.retriever,
    required this.memoryStore,
    ContextWindowManager? contextWindowManager,
    this.hardCapTokens = 4096,
    // Phase 10 ReAct 依赖（可选注入，默认 null → processMessage 不可用；
    // 由组合根装配后传入。测试用 Fake 注入）。
    this.toolProvider,
    this.toolAdapter,
    this.serviceRegistry,
    this.toolSelector,
    this.llmRuntime,
    // **懒加载**：reactRuntimeLoader/reactAdapterLoader 为 Future getter 回调，
    // 仅在 processMessage 首次调用时 await（非构造时），避免在 notifier 初始化
    // 触发 FutureProvider 副作用（activeLlmRuntimeProvider 测试下卡 loading）。
    // 优先用 [llmRuntime]/[toolAdapter] 直接值；为 null 时走 loader 懒取。
    this.reactRuntimeLoader,
    this.reactAdapterLoader,
    // toolProvider 懒 getter：与 runtime/adapter 同理，避免 notifier 构造时
    // ref.read(nebulaToolProviderProvider) 触发真实 gRPC provider 链（副作用）。
    this.reactToolProviderGetter,
    // serviceRegistry/selector 懒 getter：registry 依赖 externalQueryRepositoryProvider
    // （→ grpcCodecProvider，真实 gRPC），同样懒加载避免 notifier 构造副作用。
    this.reactRegistryGetter,
    this.reactSelectorGetter,
    // 可观测性：ReAct 链路 tracer（AI-SPEC §7 Production Monitoring）。
    // 默认 noop（不阻断测试）；生产经组合根注入 AgentTracer，采集
    // react.turn / react.tool_call / react.max_turns 事件（§7 指标）。
    AgentTracer? tracer,
  })  :         _tracer = tracer ?? const AgentTracer.noop(),
        _grounding = const GroundingChecker(),
        contextWindow = contextWindowManager ??
            ContextWindowManager(ContextWindowConfig(hardCap: hardCapTokens)),
        // 对话存储（消息落盘 + 意图状态槽）——拆出自本服务，架构优化。
        conversation = AssistantConversationStore(memoryStore: memoryStore);

  /// 人格 / k-shot / 系统提示构建（复用既有能力边界/天气技能/守卫文本）。
  final LlmContextBuilder contextBuilder;

  /// 语义 + 关键词双通道检索。
  final RagRetriever retriever;

  /// 易失会话记忆（最近窗口）。
  final InSessionMemoryStore memoryStore;

  /// 对话存储：消息落盘 + 意图状态槽（延续意图复用核心，拆自本服务）。
  final AssistantConversationStore conversation;

  /// 无状态分层预算装配器。
  final ContextWindowManager contextWindow;

  /// 硬上限兜底 token（超过则强制截断最近对话层）。
  final int hardCapTokens;

  /// Phase 10 ReAct 工具执行器（查服务→Approval→callService）。
  final NebulaToolProvider? toolProvider;

  /// Phase 10 工具适配器（provider 无关的 toProviderTools/parseToolCalls）。
  final LLMToolAdapter? toolAdapter;

  /// Phase 10 动态服务注册表（ListServices + 5min TTL 缓存）。
  final NebulaServiceRegistry? serviceRegistry;

  /// Phase 10 工具选择器（按意图选 top-K）。
  final ToolSelector? toolSelector;

  /// Phase 10 ReAct 循环的 LLM 运行时（Stream 生成，非阻塞主 Isolate）。
  final LlmRuntime? llmRuntime;

  /// ReAct runtime 懒加载器（仅在 processMessage 时 await，非构造时）。
  final Future<LlmRuntime> Function()? reactRuntimeLoader;

  /// ReAct adapter 懒加载器（仅在 processMessage 时 await，非构造时）。
  final Future<LLMToolAdapter> Function()? reactAdapterLoader;

  /// ReAct toolProvider 懒 getter（仅在 processMessage 时调用，非构造时）。
  final NebulaToolProvider Function()? reactToolProviderGetter;

  /// ReAct serviceRegistry 懒 getter（仅在 processMessage 时调用，非构造时）。
  final NebulaServiceRegistry Function()? reactRegistryGetter;

  /// ReAct toolSelector 懒 getter（仅在 processMessage 时调用，非构造时）。
  final ToolSelector Function()? reactSelectorGetter;

  /// ReAct 链路 tracer（AI-SPEC §7，可观测性；默认 noop 不阻断测试）。
  final AgentTracer _tracer;

  /// Synthesizer 忠实度校验器（收敛轮 grounding 校验用；纯函数、可单测）。
  final GroundingChecker _grounding;

  /// ReAct 循环最大轮数（Guardrail「ReAct 10 轮」）。
  static const int reactMaxTurns = 10;

  /// 同一工具调用（tool + 参数签名）连续失败阈值（通用收敛，Guardrail）。
  /// 任一外部服务（weather/web_search/...）的同一调用（tool+相同参数）连续失败
  /// 达此阈值 → 强制收敛（不再回填让模型重试），避免弱模型对确定性失败反复
  /// 重试同一调用而跑满 [reactMaxTurns]。临时性失败（网络抖动）给 1 次重试机会。
  static const int reactMaxToolFailures = 2;

  /// ReAct 单轮生成 token 上限：按 runtime 分层（本地 256 / 云端 1024）。
  ///
  /// 2026-08-29 修复：纯文本轮/收敛轮/判别式轮此前一律 `maxTokens: 256`，
  /// DeepSeek 推理模型思考链吃光预算 → `content` 空串 → UI 空气泡。
  /// 收敛到 [llmMaxTokens]（core 公共 helper）避免魔法数分散。
  static int _reactMaxTokens(LlmRuntime runtime) => llmMaxTokens(runtime);

  /// 通用工具使用引导（方案 A + 方案 B 多问题分解：prompt 事前引导，不特判任何服务）。
  ///
  /// 注入 ReAct 工具清单 system 消息，引导两点（本地弱模型与云端强模型共用）：
  /// 1. **补参途径**：某工具缺参时先判断能否用其它工具获取（如 geo_ip 可定位
  ///    用户城市），或从用户上下文推断，都拿不到才如实说明缺失，不编造。
  /// 2. **多问题逐轮分解**：用户请求含多个独立子问题时，每轮只调用一个工具
  ///    解决一个子问题，收集结果后再决定下一步，最终用 finish 综合回答——
  ///    根治弱模型把「搜AI新闻+查天气」合并成一个工具调用（Phase D 真机
  ///    验证发现弱模型单 action 槽位合并意图）。
  static const String _reactToolGuidance =
      '工具使用引导：若某工具缺少其参数，先判断能否用其它工具获取（如 geo_ip '
      '可提供用户城市），或从用户已提供的信息/对话上下文推断；无法获得时如实'
      '说明缺失，不要编造参数。若用户请求包含多个独立问题，请逐步处理：每轮'
      '先调用一个工具解决一个子问题，收集结果后再决定下一步，全部完成后用'
      'finish 综合回答，不要在一个工具调用里合并多个问题。';

  /// Synthesizer 收敛引导（local 判别式 + cloud 打字机共用，仅作 system 文本注入）。
  ///
  /// 收敛轮基于工具结果生成最终回答时的**内容忠实度**引导，补内容正确性盲区：
  /// 逐项转述每个工具结果、不遗漏关键信息、只陈述工具实际返回的事实、
  /// 缺失信息如实说明。区别于 [_reactToolGuidance]（约束工具使用/补参），
  /// 本引导约束**最终回答对工具结果的转述质量**。
  static const String _synthesizeGuidance =
      '请基于上方所有工具调用结果，给出最终回答：\n'
      '1. 逐项转述每个工具的返回结果，不要遗漏关键信息；\n'
      '2. 只陈述工具结果中实际提供的事实，不得编造工具未返回的数据；\n'
      '3. 某工具未返回所需信息时，如实说明"该信息不可用"，不要自行补全；\n'
      '4. 结合已提供的对话历史组织语言，保持回答连贯完整。';

  /// 补参引导语义词（方案 B：ReAct 事后回填引导的通用检测，不特判服务）。
  ///
  /// 工具调用结果（成功文本或异常文案）含这些词时，判定该服务在提示补参，
  /// 回填通用引导而非原样结果，让模型转向其它工具 / 本地信息 / 询问用户，
  /// 避免弱模型反复用空参重试同一调用。
  static const List<String> _paramHintMarkers = [
    '未指定',
    '请提供',
    '请填写',
    '缺少参数',
    '缺少必填参数',
    '不能为空',
  ];

  /// 是否把 [text] 判定为"服务提示补参"（命中任一词即视为补参引导）。
  static bool _isParamHint(String text) =>
      _paramHintMarkers.any(text.contains);

  /// 把工具执行结果 [output]（Map / String / 其它）展平为可检测文本。
  ///
  /// 供方案 B 判断结果是否在提示补参：Map（如 weather 的
  /// `{'formatted': '未指定城市...'}`）取各字段值拼接，String 直接用，
  /// 其它类型经 toString。不抛出、不改变原始结果。
  static String _resultToText(Object? output) {
    if (output is String) return output;
    if (output is Map) {
      return output.values
          .map((v) => v is String ? v : v?.toString() ?? '')
          .join(' ');
    }
    return output?.toString() ?? '';
  }

  /// ReAct 是否已装配（toolProvider 或 getter 存在）——供 AssistantChatSkill
  /// 判断走 ReAct 还是 legacy 文本路径。
  bool get isReactEnabled =>
      toolProvider != null ||
      reactToolProviderGetter != null ||
      reactRegistryGetter != null;

  /// 将持久化会话消息转为 LlamaChatMessage（role 映射）。
  List<LlamaChatMessage> _toChatMessages(List<AssistantSessionMessage> msgs) =>
      msgs.map((m) {
        final role = m.role == AssistantMessageRole.user
            ? LlamaChatRole.user
            : m.role == AssistantMessageRole.assistant
                ? LlamaChatRole.assistant
                : LlamaChatRole.system;
        return LlamaChatMessage.fromText(role: role, text: m.content);
      }).toList();

  /// 实际注入上下文的完整 system 文本（raw persona prompt + 【能力边界】+
  /// 数学 + 技能 + 【不可覆盖指令】后缀）。CR-05（2026-09-01）：泄漏检测基准
  /// 统一用它而非 raw [AssistantPersona.systemPrompt]——0.5B 复述常从后缀
  /// 区域开始，旧基准漏判。供 ReAct 路径与 [AssistantChatSkill] 终检共用。
  static String systemPromptFor(AssistantPersona persona) =>
      const LlmContextBuilder().buildSystemPrompt(_toCharacterRole(persona));

  /// 由 [AssistantPersona] 桥接构造 [CharacterRole]，复用既有系统提示组装。
  static CharacterRole _toCharacterRole(AssistantPersona persona) =>
      CharacterRole(
        id: persona.id,
        name: persona.name,
        icon: persona.avatarEmoji,
        description: persona.description,
        systemPrompt: persona.systemPrompt,
        isBuiltin: persona.isBuiltin,
        // 用人格声明的最大生成 token（模型 context 预算），而非固定 hardCap。
        // 该值会传给 role 切换配置，约束单次生成上限（WR-07）。
        maxTokens: persona.maxTokens,
      );

  /// 记录一条 user 意图到状态槽（供延续意图复用）——委托 [conversation]。
  ///
  /// [query] 为延续意图时不更新槽（保持上一话题）；否则更新为当前 query。
  /// 应在用户消息落盘/入窗口时调用，保证槽始终指向「最近一次实质性问题」。
  void trackTopic(String query) => conversation.trackTopic(query);

  /// 当前会话最近一次实质 user 意图（状态槽，测试 / 可观测用）。
  @visibleForTesting
  String get lastTopic => conversation.lastTopic;

  /// 判断 [query] 是否为延续意图（独立短词命中延续词表）。
  bool isContinuation(String query) => conversation.isContinuation(query);

  /// 归一化延续指令（架构级缓解 0.5B 小模型"下一个"不延续，替代堵 prompt 漏洞）。
  ///
  /// 委托 [conversation.normalizeContinuation]（意图状态槽实现已拆出）。
  String normalizeContinuation(
    String query,
    List<AssistantSessionMessage> history,
  ) =>
      conversation.normalizeContinuation(query, history);

  /// 构建单轮推理上下文。
  ///
  /// 流程：persona + 系统提示（LlmContextBuilder）→ 易失最近窗口
  /// （InSessionMemoryStore）→ 检索相关历史（RagRetriever）→
  /// ContextWindowManager 分层装配 + 预算裁剪 → 转 LlamaChatMessage。
  ///
  /// [query] 为空时检索器退化为「最近 topK」，不依赖 embedding 就绪。
  ///
  /// [maxTokens] 为模型真实上下文上限（来自 [AssistantPersona.maxTokens]），
  /// 用于钳制硬上限：构造时的 [hardCapTokens] 不能超过模型窗口，否则长会话
  /// 组装出的上下文会超出模型 contextSize 触发 llama 层截断/报错（WR-02）。
  Future<BuiltRequest> buildRequest({
    required String sessionId,
    required AssistantPersona persona,
    required String userQuery,
    int? maxTokens,
  }) async {
    // 1. 人格 + 系统提示（已含 k-shot 与能力声明前缀）。
    final systemPrompt =
        contextBuilder.buildSystemPrompt(_toCharacterRole(persona));

    // 2. 易失最近窗口（时间升序：最早→最新）。
    final recent = memoryStore.recent;

    // 3. 检索锚点作为检索候选（懒加载，首次从 DB 读全量后内存缓存；D-08）。
    //    排除 system 角色，system 仅作固定提示。
    final history = await memoryStore.loadRetrievalAnchor();
    final candidates = history
        .where((m) => m.role != AssistantMessageRole.system)
        .toList();

    // 4. 语义 + 关键词检索 top-k（query 为空时退化为最近）。
    final retrieved = await retriever.retrieve(
      query: userQuery,
      candidates: candidates,
      topK: 8,
    );
    // 检索结果排除已落在易失窗口内的消息，避免重复。
    final recentIds = recent.map((m) => m.id).toSet();
    final retrievedFiltered =
        retrieved.where((m) => !recentIds.contains(m.id)).toList();

    // 5. 分层装配 + 预算裁剪（ContextWindowManager 消费 AssistantSessionMessage）。
    //    硬上限钳制到模型真实窗口 [maxTokens]，避免超出 contextSize（WR-02）。
    final effectiveHardCap =
        (maxTokens != null && maxTokens > 0 && maxTokens < hardCapTokens)
            ? maxTokens
            : hardCapTokens;
    final built = contextWindow.build(
      systemPrompt: systemPrompt,
      personaPrompt: '',
      pinned: memoryStore.resolvePinned(),
      retrieved: retrievedFiltered,
      recent: recent,
      config: ContextWindowConfig(hardCap: effectiveHardCap),
    );

    return BuiltRequest(
      messages: _toChatMessages(built.messages),
      totalTokens: built.totalTokens,
      truncatedByHardCap: built.truncatedByHardCap,
      layerTokens: built.layerTokens,
    );
  }

  /// Phase 10 ReAct 循环入口（FC-05，A4：集成到 [AssistantService]，不新建
  /// 独立 AssistantSession 类）。
  ///
  /// 流程：注入工具定义（Registry 动态发现 → ToolSelector top-K →
  /// LLMToolAdapter.toProviderTools）→ LlmRuntime.generate → parseToolCalls →
  /// NebulaToolProvider.executeToolCall（Approval + callService）→ 结果消毒回填 →
  /// 循环（≤ [reactMaxTurns] 轮硬上限）。
  ///
  /// 收敛：模型无工具调用（空 tool_calls）即终止返回最终文本；达 10 轮强制
  /// 终止回滚到文本回复（Guardrail「ReAct 10 轮」）。单 tool 失败隔离
  /// （AppException 上抛由调用方 catch）不中断整轮。
  ///
  /// [userQuery] 为用户消息；[cancelToken] 支持中途取消（每轮 + 每 chunk 检查，
  /// 满足 stopGeneration 语义）。[reactTracer] 为可选 tracer（优先于构造注入的
  /// [_tracer]，使调用方可传入 SkillContext.tracer 与 Executor 同源）。
  /// 返回**最终收敛文本的流式**：工具调用轮不产出
  /// token（工具 JSON 不可见），仅收敛轮产出最终回复（可逐 chunk 流式）。
  /// 依赖 [toolProvider]/[toolAdapter]/[serviceRegistry]/[toolSelector]/
  /// [llmRuntime] 任一为 null 时抛 [StateError]（ReAct 未装配）。
  Stream<String> processMessageStream(
    String userQuery, {
    AssistantPersona? persona,
    CancellationToken? cancelToken,
    AgentTracer? reactTracer,
  }) async* {
    final tracer = reactTracer ?? _tracer;

    // 懒加载（仅此处触发，不阻塞 notifier 构造）：优先直接值，为 null 时经
    // getter/loader。reactToolProviderGetter 经 ref.read 触发真实 provider 链，
    // 因此仅在 processMessage 被调用时执行（测试不调 processMessage 则无副作用）。
    final provider = toolProvider ?? reactToolProviderGetter?.call();
    final registry = serviceRegistry ?? reactRegistryGetter?.call();
    final selector = toolSelector ?? reactSelectorGetter?.call();
    if (provider == null || registry == null || selector == null) {
      throw StateError('AssistantService ReAct 依赖未装配（toolProvider/'
          'serviceRegistry/toolSelector 任一为 null）');
    }
    // 懒加载 runtime/adapter：优先直接值；为 null 时经 loader。
    final runtime = llmRuntime ?? await reactRuntimeLoader?.call();
    final adapter = toolAdapter ?? await reactAdapterLoader?.call();
    if (runtime == null || adapter == null) {
      throw StateError('AssistantService ReAct 依赖未装配（llmRuntime/toolAdapter'
          ' 及其 loader 均为 null）');
    }

    // 注入历史上下文：让模型能联系之前的对话（否则每轮只见当前问题，忘记上文）。
    // ReAct 路径（isReactEnabled=true 时走 processMessageStream）此前绕过
    // [buildRequest] 的上下文组装（memoryStore.recent + 检索锚点 + 预算裁剪），
    // 导致 always cloud / ReAct 装配后对话无法联系上下文。
    // - 排除 system 角色（persona 提示 / 检索摘要），system 仅作固定提示，由下方
    //   ReAct 的 tool 槽管理。
    // - 当前 user 消息已在 sendMessage → recordUserMessage 时追加到 recent 末尾，
    //   故排除最后一条，再以（可能经 normalizeContinuation 归一化后的）[userQuery]
    //   作为本轮 user 消息，避免重复。
    final recentNonSystem = memoryStore.recent
        .where((m) => m.role != AssistantMessageRole.system)
        .toList();
    final historyMsgs = recentNonSystem.isNotEmpty
        ? recentNonSystem.sublist(0, recentNonSystem.length - 1)
        : recentNonSystem;
    // 预算裁剪历史：ContextWindowManager 按 token 限制最近对话（recentBudget +
    // hardCap），避免长对话撑爆模型窗口（recent 只按条数截断到 40，40 条长消息
    // 的 token 数远超模型 contextSize，尤其 ReAct 还要叠加工具定义/回填/当前问题）。
    // 只裁剪 recent 层，system/persona 由 ReAct 的 tool 槽另行管理。
    //
    // recentBudget=1200（中记忆平衡档，约最近 5~8 轮）：2400 token 对「联系上下文」
    // 过多，每次请求带满会显著拖慢云端 prefill（输入处理）与生成。1200 token 足够
    // 记住最近对话脉络，且输入大幅减小 → 生成明显加快。hardCap=3000 为历史留
    // 2400→3000 内余量，兼顾 ReAct 工具定义/回填/当前问题的空间。
    final builtHistory = contextWindow.build(
      systemPrompt: '',
      recent: historyMsgs,
      config: const ContextWindowConfig(recentBudget: 1200, hardCap: 3000),
    );
    final historyToInject = builtHistory.messages
        .where((m) => m.role != AssistantMessageRole.system)
        .toList();
    // 2026-09-01 泄漏检测基准（CR-05）：0.5B 复述的通常是**注入上下文的完整
    // system 文本**（raw persona prompt + 【能力边界】+ 数学 + 技能 + 【不可覆盖
    // 指令】），而非仅原始 persona.systemPrompt——旧基准只查 raw，模型从后缀
    // 区域开始复述时全部漏判（用户实测「提示语泄露未缓解」）。此处一次计算
    // 实际注入文本，注入与泄漏检测共用同一基准（单一事实源）。
    final builtSystemPrompt = persona != null
        ? contextBuilder.buildSystemPrompt(_toCharacterRole(persona))
        : '';
    final messages = <ChatMessage>[
      // PERF/人格桥接：persona 系统提示固定为槽 0（每轮只注入一次，不随工具
      // 更新），使内置人格（默认友好/高冷/毒舌…）的说话方式在 ReAct 装配后
      // 仍然生效——此前 ReAct 路径 systemPrompt: ''，人格完全丢失。
      if (persona != null)
        ChatMessage(role: 'system', content: builtSystemPrompt),
      for (final m in historyToInject)
        ChatMessage(
          role: m.role == AssistantMessageRole.user ? 'user' : 'assistant',
          content: m.content,
        ),
      ChatMessage(role: 'user', content: userQuery),
    ];

    // system 消息只注入一次，后续轮更新（移除旧的后插入新的），避免重复。
    // 槽 0 已被 persona 占用时（persona != null），工具定义从槽 1 起。
    final systemSlotIndex = persona != null ? 1 : 0;

    var lastFailureMessage = '';
    var convergedByFailure = false;
    // 是否已执行过工具调用（方案 A 云端收敛轮打字机判定）：工具调用后的下一轮
    // 在云端 runtime（isLocal=false）下放弃判别式 JSON，让模型输出自然语言并
    // 逐 chunk 流式透传（打字机）。
    var hasToolResult = false;
    // 方案 A 收敛轮已尝试过一次（首块 `{` 被前缀判别拦截后 fall through 判别式），
    // 避免下一轮重复进入方案 A 短路导致无限循环（有 reactMaxTurns 兜底但更稳妥）。
    var convergenceAttempted = false;
    final Map<String, int> toolFailures = {};
    // 重试同一调用达阈值即收敛，避免 ReAct 跑满上限。
    // 不针对具体服务——任一外部服务确定性失败（参数值无效/服务不可用）反复
    // 通用收敛状态：同一调用（tool+参数签名）连续失败计数，跨轮累加。
    // Synthesizer：本轮已执行工具的结构化结果累积（供收敛轮忠实度校验用，
    // 与 messages 里 tool:xxx 文本回填互补——这里保留原始结构化输出）。
    final List<ToolResult> collectedResults = [];

    var turn = 0;
    while (turn < reactMaxTurns) {
      cancelToken?.throwIfCanceled();

      // 1. 注入工具定义：动态发现 → ToolSelector top-K → provider 格式
      //    取消检查：registry.list() 是网络 RPC，检查取消避免已取消时仍请求
      cancelToken?.throwIfCanceled();
      final services = await registry.list();
      final selected = selector.select(services, userQuery);
      final toolDefs = adapter.toProviderTools(selected);
      // 可观测性：每轮 ReAct 记录（工具数 / 是否注入工具）
      tracer.trace(
        'react.turn',
        data: <String, dynamic>{
          'turn': turn,
          'services': selected.length,
          'tools': toolDefs.length,
        },
      );
      // 更新 system 消息（移除旧的再插入新的，避免多轮后重复堆积）
      if (messages.length > systemSlotIndex && messages[systemSlotIndex].role == 'system') {
        messages.removeAt(systemSlotIndex);
      }
      if (toolDefs.isNotEmpty) {
        messages.insert(
          systemSlotIndex,
          ChatMessage(
            role: 'system',
            content: '可用工具：${_encodeTools(toolDefs)}。'
                '$_reactToolGuidance'
                '如需调用工具，输出工具调用 JSON；否则直接回答用户。',
          ),
        );
      }

      // 2. 生成（低 temp 提升工具选择确定性，非阻塞主 Isolate）。
      //    取消检查：generate 调用前再检查一次，避免首个 chunk 到达前无法取消。
      cancelToken?.throwIfCanceled();
      // B' 纯文本轮短路（P1 打字机）：本轮未选中任何可用工具（selector 判
      // 定无需工具/直接回答）时，放弃判别式 JSON 约束，让 runtime 裸生成
      // 自由文本并**逐 chunk 流式透传**——真打字机效果。
      //
      // 判别式 finishSchema 需模型完整生成 `{"type":"finish","text":"..."}`
      // 才能被 parseReActStep 解析出 text，整段生成完才 yield，UI 数秒
      // loading 无打字机（用户误判网络/服务慢）。纯文本轮无工具可选，
      // 模型只需自由文本，判别式约束纯属多余（还强制模型把普通回答包 JSON
      // 再解包）。
      //
      // 治理不削弱：Phase C 治的垃圾泄漏是「有工具却输出残缺 JSON 进 UI」；
      // 纯文本轮无工具可执行，模型自由文本（等同普通无工具聊天）直接给用户，
      // 无残缺 JSON 泄漏风险。判别式约束仅保留给有工具轮（action/finish 判定
      // 与工具调用需结构化）。
      //
      // **2026-08-31 修复（CR-02）**：云端模型在带工具上下文中可能**概率性**
      // 输出判别式 JSON（`{"type":"finish","text":"..."}`）——即使本轮无工具
      // 可选（selector 判定直接回答），历史轮次的工具定义/JSON 示例会诱导模型
      // 沿用 JSON 外壳。旧实现裸生成逐 chunk 透传，这类 JSON 原样泄漏到 UI
      // （用户报告真机偶现）。新增**首块前缀判别**（复用云端收敛轮 StreamIterator
      // peek 模式）：首块以 `{` 开头 → fall through 到下方判别式安全网
      // （`_buildToolCallSchema([])` 返回 finish-only schema，强制模型输出
      // `{"type":"finish","text":"..."}` 并由 `parseReActStep` 解包出 text，
      // 不泄漏 JSON 外壳）；否则逐 chunk 流式透传打字机。
      //
      // CR-04 修订（2026-09-01）：**恢复 local 裸透传**——CR-04 曾把 local
      // 整体切到判别式路径（GBNF finish-only + temp 0.3）根治复述泄漏，但
      // 副作用是**人格表现被压制**（用户反馈「多次生成回复没人格，只有泄漏
      // 场景才体现元气」：0.5B 被 JSON 外壳绑架，text 敷衍平淡）。local 恢复
      // 自由文本透传（0.5B 自然输出、人格表现空间），泄漏治理改为**中段实时
      // 检测截断**（下方透传循环内：累积文本出现任一完整 system 区域原文即
      // 截断，泄漏窗口从「完整复述」缩小到「首个区域」）。cloud 不受影响
      // （强模型复述低概率，继续裸透传打字机）。
      if (selected.isEmpty && !convergenceAttempted) {
        runtime.setTools(const []);
        // ignore: avoid_print
        print('[ReAct] turn=$turn 纯文本轮短路（无工具）');
        final stream = StreamIterator(
          runtime.generate(
            messages: messages,
            temp: 0.3,
            maxTokens: _reactMaxTokens(runtime),
          ),
        );
        // 取首个非空 chunk 做 JSON 前缀判别（不浪费 generate）。
        String? first;
        while ((first == null || first.isEmpty) && await stream.moveNext()) {
          first = stream.current;
          cancelToken?.throwIfCanceled();
        }
        // 模型输出以 `{`（判别式 JSON）开头，或**首块与 persona systemPrompt
        // 前缀锚匹配**（「【人设】…」原文复述）→ 不流式，fall through 到判别式
        // 安全网（finish-only schema 强制解包）。
        //
        // CR-03 精度修正（2026-09-01）：**不**用笼统的 `startsWith('【')`——
        // 正常回答可能以「【」开头（如用户要求「用【重要】标注」），会误伤
        // 拦截导致 UI 空结果。改用 [isSystemPromptLeak]（比较前 12 字符锚），
        // 仅当首块确实以 persona systemPrompt 原文开头（复述特征）才拦截。
        // 首块已被消费，故先释放生成流再 continue，让判别式路径用干净上下文
        // 重生成。`first == null`（模型零输出）同样 fall through，避免空气泡。
        final trimmed = first?.trim() ?? '';
        if (first == null ||
            trimmed.startsWith('{') ||
            (builtSystemPrompt.isNotEmpty &&
                isSystemPromptLeak(trimmed, builtSystemPrompt))) {
          await stream.cancel();
          // 标记已尝试：下一轮 selected 仍为空时不再进本短路（防死循环），
          // 直接走下方判别式路径（finish-only schema 解包）。
          convergenceAttempted = true;
          // ignore: avoid_print
          print('[ReAct] 纯文本轮首块为 JSON/persona 复述 → 判别式安全网');
          continue;
        }
        // 纯文本路径：逐 chunk 流式透传（打字机），并**实时检测中段复述**。
        // 本地弱模型可能先输出正常前缀、再从某处照抄 system 区域——首块判别
        // 只查首块无法拦截。累积已透传文本，一旦出现**任一完整 system 区域
        // 原文**（逐字照抄特征）判定开始复述 → 立即截断剩余并降级提示。
        // 泄漏窗口从「完整复述（数百字符）」缩小到「首个区域（数十字符）」，
        // 人格（自由文本）与防泄漏取得平衡。
        final leakBuf = StringBuffer(first);
        yield first;
        while (await stream.moveNext()) {
          final chunk = stream.current;
          cancelToken?.throwIfCanceled();
          if (builtSystemPrompt.isNotEmpty &&
              _containsAnySystemSection(
                leakBuf.toString() + chunk,
                builtSystemPrompt,
              )) {
            await stream.cancel();
            // ignore: avoid_print
            print('[ReAct] 纯文本轮中段复述 system → 截断剩余');
            yield '（检测到系统提示被复述，已截断）';
            return;
          }
          leakBuf.write(chunk);
          yield chunk;
        }
        return;
      }
      // 方案 A 云端收敛轮打字机（P1 扩展）：工具调用后的收敛轮在云端 runtime
      // （isLocal=false，强模型可信）下放弃判别式 JSON，让模型直接输出自然语言
      // 并**逐 chunk 流式透传**——真打字机。
      //
      // 问题：判别式收敛轮需模型完整生成 `{"type":"finish","text":"..."}` 才能
      // yield，且云端 SSE 因 `bufferText: tools||schema` 强制缓冲整包文本 --
      // 无逐 chunk 流式，UI 数秒 loading 无打字机。
      //
      // 方案（比 B'' 稳健）：收敛轮 `setTools([])` + 不传 outputSchema（模型输出
      // 纯文本，`bufferText=false` 逐 chunk yield）。**首块前缀判别**：若首块以
      // `{` 开头（模型可能输出 JSON/action），fall through 到判别式安全网（不泄漏）；
      // 否则逐 chunk 流式透传打字机。流结束用 `parseReActStep` 后验——云端无 tools
      // 时模型不会输出 action，后验几乎必然 ReActFinish，兜底安全。
      //
      // 治理不削弱：Phase C 治的垃圾泄漏是「弱本地模型有工具却输出残缺 JSON」；
      // 云端强模型在无 tools 注入时直接输出自然语言，无残缺 JSON 泄漏风险（且
      // 首块 `{` 前缀判别 + 后验双重兜底）。本地 runtime（`isLocal==true`）仍走
      // 判别式路径（GBNF 约束防垃圾），本短路不触发。
      if (hasToolResult && !runtime.isLocal && !convergenceAttempted) {
        runtime.setTools(const []);
        // Synthesizer：云端打字机收敛轮注入忠实度引导（仅 system 文本，不新增
        // schema 约束，避免破坏打字机）。收敛产出因已逐 chunk 透传无法实时拦截，
        // 故只做 prompt 引导 + 收敛后 `react.answer` 审计打点（不实时降级）。
        _injectSynthesizeGuidance(messages, collectedResults);
        final stream = StreamIterator(
          runtime.generate(
            messages: messages,
            temp: 0.3,
            maxTokens: _reactMaxTokens(runtime),
          ),
        );
        // 取首个非空 chunk 做前缀判别（用 StreamIterator peek，不浪费 generate）。
        String? first;
        while ((first == null || first.isEmpty) && await stream.moveNext()) {
          first = stream.current;
          cancelToken?.throwIfCanceled();
        }
        // 模型输出以 `{` 开头（可能为 action JSON / 判别式 JSON）→ 不流式，
        // fall through 到下方判别式路径（保留 Phase C 安全网，不泄漏到 UI）。
        // 注意：首块已被消费，fall through 需重新生成——此处 return 前在循环
        // 外重构 messages，让判别式路径用干净上下文。
        // 另：`first == null`（模型零输出，流耗尽）同样 fall through 到判别式
        // 重生成（outputSchema 约束保证有输出），避免静默 return 空气泡。
        if (first == null || first.trim().startsWith('{')) {
          // 回填引导：明确要求收敛轮以自然语言回答（避免重复 action）。
          messages.insert(
            systemSlotIndex,
            const ChatMessage(
              role: 'system',
              content: '请根据上方的工具调用结果，直接以自然语言给出最终回答，'
                  '不要输出任何 JSON。',
            ),
          );
          // 释放未消费完的生成流（避免泄漏），并标记收敛轮已尝试：下一轮走
          // 判别式安全网（outputSchema 约束保证有输出），避免重复短路无限循环。
          await stream.cancel();
          convergenceAttempted = true;
          continue;
        }
        // 纯文本路径：逐 chunk 流式透传（打字机）。此处 first 必非 null
        //（null 分支已在上方 continue 走判别式重生成）。
        yield first;
        while (await stream.moveNext()) {
          final chunk = stream.current;
          cancelToken?.throwIfCanceled();
          yield chunk;
        }
        // ignore: avoid_print
        print('[ReAct] 云端收敛轮打字机 done，first.length=${first.length}');
        // Synthesizer：云端打字机收敛已逐 chunk 透传、无法后置实时校验，仅打
        // `react.answer` 审计事件（标记是否有工具结果可校验），供人工审计闭环。
        tracer.trace(
          'react.answer',
          data: <String, dynamic>{
            'tools': collectedResults.map((r) => r.name).toList(),
            'groundingAudit': collectedResults.isNotEmpty,
            'isLocal': false,
          },
        );
        return;
      }
      final callSchema = _buildToolCallSchema(selected);
      // Phase 10 原生 fc（10-A）：把当前轮选中的工具定义注入 runtime（每轮
      // selected 可能变，循环内每次 generate 前设置）。云端 runtime（Custom/
      // Anthropic）经 setTools 把原生 tools 写进请求体，使模型输出原生
      // tool_calls[]/tool_use[]；本地 LlamadartRuntime 默认 no-op 忽略（走 GBNF）。
      // toolDefs 对云端 adapter（OpenAi/AnthropicToolAdapter）即原生 tools 格式。
      runtime.setTools(toolDefs);
      // Phase C 判别式：有工具轮用判别式双态 schema（type:finish/action）做
      // GBNF 约束。旧实现 `hasToolResult ? null`（收敛轮 outputSchema=null /
      // grammar=false）导致弱模型自由输出垃圾（`tool:weather result=...`/
      // `query:...`），现由 finish 分支约束模型输出
      // `{"type":"finish","text":"..."}`，根治垃圾泄漏（BLOCKER-01/04）。
      final stream = runtime.generate(
        messages: messages,
        outputSchema: callSchema,
        temp: 0.3,
        maxTokens: _reactMaxTokens(runtime),
      );

      // 3. 流式收集：逐 chunk 累积（供解析判断），同时每 chunk 检查取消
      //    （流式打字期间可 stopGeneration）。
      final text = await _collectStreamCancellable(stream, cancelToken);

      // 4. 判别式单轮解析（LangChain AgentFinish/AgentAction 对齐）：
      //    finish → 收敛 yield；action → 执行工具；invalid → 回填引导重试
      //    （受 [reactMaxTurns] 保护），而非当作收敛产出（根治垃圾泄漏，
      //    替代 `_isGarbageConvergence` 正则补丁）。
      final step = await adapter.parseReActStep(
        Stream<String>.fromIterable([text]),
        outputSchema: callSchema,
      );
      final calls = switch (step) {
        ReActFinish() => <ToolCall>[],
        ReActAction(:final calls) => calls,
        ReActInvalid() => <ToolCall>[],
      };
      if (step is ReActFinish) {
        // 收敛：模型声明最终回答，流式产出。
        // 判别式 `{"type":"finish","text":"..."}` 时用提取的 text 字段
        // （LocalToolAdapter），回退到流收集原文（云端原生/默认实现）。
        final answer = step.text ?? text;
        // CR-03（2026-08-31 ~ 09-01）：persona systemPrompt 复述后验——本地弱
        // 模型可能把 system 消息原文（「【人设】【说话方式】…」）完整复述进 text
        // 字段（GBNF 只约束 JSON 外壳、不约束内容）。**区域标准化**：先尝试剥离
        // system 区域、恢复真实最终回答；剥离后为空（纯复述无真实内容）才降级
        // 提示重试，避免「复述后又给了真实回答」被整体丢弃。
        if (persona != null &&
            persona.systemPrompt.isNotEmpty &&
            (isSystemPromptLeak(answer, builtSystemPrompt) ||
                containsSystemPromptSections(answer, builtSystemPrompt))) {
          tracer.trace('react.system_prompt_leak', data: {'len': answer.length});
          final restored = stripSystemPromptLeak(
            answer,
            builtSystemPrompt,
          );
          if (restored != null && restored.isNotEmpty) {
            yield restored;
          } else {
            yield '（检测到系统提示被复述，请重新发送或稍后再试）';
          }
          return;
        }
        // Synthesizer：local 判别式收敛整段生成完才 yield，可做**实时**忠实度
        // 校验——不通过（明显未基于工具结果，编造/漏转述）降级为提示文本，
        // 不把可能胡编的答案直接抛给用户。云端打字机路径（下方短路）因逐
        // chunk 已透传，仅做 prompt 引导 + 审计打点，不实时拦截。
        final downgraded = _synthesizeConverged(answer, collectedResults);
        yield downgraded;
        return;
      }
      if (step is ReActInvalid) {
        messages.add(
          const ChatMessage(
            role: 'assistant',
            content: '您输出了无法解析的内容。请输出如下 JSON 之一：'
                '{"type":"finish","text":"<最终回答>"} 或 '
                '{"type":"action","tool":"<id>","arguments":{...}}。',
          ),
        );
      }

      // 5. 执行每个工具调用（Approval + callService，单 tool 失败隔离）。
      //    ReActFinish 已 return；ReActInvalid 已回填引导（calls 为空，不迭代）。
      //    **并发执行**（方案 B 多工具）：一轮内多个 call 用 [Future.wait] 并行
      //    执行（工具间无依赖时并行加速），为 Phase 10 并行 tool calls 铺路；
      //    单 call 失败隔离 + toolFailures 收敛逻辑保持在各自任务内，互不中断。
      //    收敛判定（convergedByFailure）在全部并发任务落定后统一评估。
      final convergedBy = (await Future.wait(
        [
          for (final call in calls)
            _executeOneToolCall(
              call,
              provider: provider,
              adapter: adapter,
              messages: messages,
              toolFailures: toolFailures,
              collectedResults: collectedResults,
              cancelToken: cancelToken,
              tracer: tracer,
            ),
        ],
      ))
          .whereType<String>()
          .toList(growable: false);
      // 方案 A：本轮执行了工具调用 → 下一轮进入云端收敛打字机短路（if 非空）。
      if (calls.isNotEmpty) {
        hasToolResult = true;
      }
      if (convergedBy.isNotEmpty) {
        convergedByFailure = true;
        lastFailureMessage = convergedBy.first;
      }
      if (convergedByFailure) {
        // 同一调用连续失败达阈值 → 收敛：产出带错误说明的最终回复，不再进入下一轮。
        tracer.trace(
          'react.converge',
          data: <String, dynamic>{
            'reason': 'tool_failure',
            'detail': lastFailureMessage,
          },
        );
        yield '（$lastFailureMessage）';
        return;
      }
      turn++;
    }

    // 达 10 轮强制终止，回滚到文本回复
    tracer.trace('react.max_turns', data: <String, dynamic>{'turns': reactMaxTurns});
    yield '（已达到工具调用上限，未收敛）';
  }

  /// Phase 10 ReAct 一次性入口（兼容旧 API / 测试）：聚合 [processMessageStream]
  /// 为完整文本。工具调用轮无 token，仅收敛文本被聚合。
  Future<String> processMessage(
    String userQuery, {
    AssistantPersona? persona,
    CancellationToken? cancelToken,
    AgentTracer? reactTracer,
  }) async {
    final buffer = StringBuffer();
    await for (final chunk in processMessageStream(
      userQuery,
      persona: persona,
      cancelToken: cancelToken,
      reactTracer: reactTracer,
    )) {
      buffer.write(chunk);
    }
    return buffer.toString();
  }

  /// 构造判别式双态 schema（Phase C，LangChain AgentFinish/AgentAction 对齐）：
  /// 模型每轮输出 `{"type":"finish","text":"<回答>"}` 或
  /// `{"type":"action","tool":"<id>","arguments":{...}}`（GBNF 全程约束）。
  ///
  /// - [ReActFinish] 分支：`type:finish` + `text`（宽松 string，决策2）。收敛轮
  ///   也有 GBNF 结构约束，弱模型不再 `outputSchema=null` 自由输出（根治
  ///   `tool:weather result=...`/`query:...` 泄漏）。
  /// - [ReActAction] 分支：`type:action` + `tool`（单值枚举）+
  ///   `arguments`（候选服务真实 inputSchema，required 强制必填参数，根治
  ///   `arguments:{}` 空参调用）。
  /// - `type` 用 string（决策3），GBNF 约束 `finish`/`action` 二值。
  ///
  /// 无可用服务时仅返回 finish 分支（模型只能输出最终回答）。
  /// 必须用「仅 input」的 inputSchemaUnsupported（BLOCKER-02，2026-08-11）。
  static SchemaNode _buildToolCallSchema(List<NebulaService> services) {
    const finishSchema = SchemaObject(
      properties: {
        'type': SchemaField(
          SchemaEnum(['finish']),
          required: true,
        ),
        'text': SchemaField(
          SchemaString(),
          required: true,
        ),
      },
      required: ['type', 'text'],
    );

    final usable = services
        .where((s) => !s.inputSchemaUnsupported)
        .toList(growable: false);
    if (usable.isEmpty) return finishSchema;

    // 单个候选 action envelope：`{type:action, tool:<该服务>, arguments:<inputSchema>}`。
    SchemaObject actionEnvelopeFor(NebulaService s) => SchemaObject(
          properties: {
            'type': const SchemaField(
              SchemaEnum(['action']),
              required: true,
            ),
            'tool': SchemaField(
              SchemaEnum([s.serviceId]),
              required: true,
            ),
            'arguments': SchemaField(
              s.inputSchema,
              required: true,
            ),
          },
          required: ['type', 'tool', 'arguments'],
        );

    final envelopes = [for (final s in usable) actionEnvelopeFor(s)];
    return SchemaUnion([finishSchema, ...envelopes]);
  }

  /// 把工具定义列表编码为注入提示文本。
  static String _encodeTools(List<Map<String, dynamic>> toolDefs) =>
      toolDefs.map((t) => t['prompt'] ?? t.toString()).join('\n');

  /// 执行单个工具调用（方案 B 多工具：被 ReAct 并发执行层逐个调用）。
  ///
  /// 返回 [String]?——非 null 表示该调用**同一签名连续失败达 [reactMaxToolFailures]**
  /// 需触发收敛（值为带错误说明的最终回复）；null 表示正常（成功 / 首次失败已回填，
  /// 允许模型下一轮重试）。由并发层用 `Future.wait` 聚合后统一评估收敛。
  ///
  /// 保持原顺序执行的全部语义（单 tool 失败隔离 / toolFailures 累计 / 方案 B
  /// 补参引导 / tracer 埋点），仅从 for 循环体内抽出以便并发调用。
  ///
  /// [messages] 为共享的可变消息列表：多个并发任务可能同时追加，Dart 单线程
  /// 事件循环下 add 原子，无竞态。
  Future<String?> _executeOneToolCall(
    ToolCall call, {
    required NebulaToolProvider provider,
    required LLMToolAdapter adapter,
    required List<ChatMessage> messages,
    required Map<String, int> toolFailures,
    // Synthesizer：成功执行的工具结果累积（供收敛轮忠实度校验用）。
    required List<ToolResult> collectedResults,
    CancellationToken? cancelToken,
    AgentTracer? tracer,
  }) async {
    cancelToken?.throwIfCanceled();
    final sw = Stopwatch()..start();
    try {
      final result = await provider.executeToolCall(call);
      // Synthesizer：累积成功工具结果（供收敛轮忠实度校验）。
      collectedResults.add(result);
      // 方案 B：通用补参引导。工具结果若命中"提示补参"语义词（如 weather 缺
      // city 返回"未指定城市"），回填通用引导而非原样结果，让模型转向其它工具
      // （如 geo_ip）或询问用户补充参数，避免弱模型反复用空参重试同一调用。
      final resultText = _resultToText(result.output);
      if (_isParamHint(resultText)) {
        messages.add(
          ChatMessage(
            role: 'assistant',
            content: 'tool:${call.name} 提示需要补充参数：$resultText。'
                '请优先考虑用其它工具获取该参数（如 geo_ip 提供用户城市），'
                '或从用户上下文推断；无法获得时向用户询问，不要编造。',
          ),
        );
      } else {
        messages.add(adapter.formatToolResult(call, result).toChatMessage());
      }
      // 可观测性：工具调用成功（含耗时）
      tracer?.trace(
        'react.tool_call',
        data: <String, dynamic>{
          'serviceId': call.name,
          'ok': true,
          'elapsedMs': sw.elapsedMilliseconds,
        },
      );
      return null;
    } catch (e) {
      // 单 tool 失败隔离 + 通用收敛：同一调用（tool+参数签名）连续失败达
      // [reactMaxToolFailures] → 返回收敛信号。解决弱模型对确定性失败（参数值
      // 无效/服务不可用）反复重试同一调用导致 ReAct 跑满 [reactMaxTurns] 的
      // 问题；对任意外部服务通用（不特判服务）。
      final sigKey = jsonEncode([call.name, call.arguments]);
      toolFailures[sigKey] = (toolFailures[sigKey] ?? 0) + 1;
      if (toolFailures[sigKey]! >= reactMaxToolFailures) {
        final failureMessage = '服务「${call.name}」调用失败：$e';
        // 可观测性：失败触发收敛（含耗时）
        tracer?.trace(
          'react.tool_call',
          data: <String, dynamic>{
            'serviceId': call.name,
            'ok': false,
            'elapsedMs': sw.elapsedMilliseconds,
            'error': e.toString(),
          },
        );
        return failureMessage;
      }
      // 首次失败：错误回填给模型，允许一次重试（临时性失败可恢复）。
      // 方案 B：若异常本身是"提示补参"（如服务端缺参报错），回填通用引导，
      // 让模型考虑用其它工具 / 询问用户，而非反复用同一空参重试。
      final errText = e.toString();
      messages.add(
        ChatMessage(
          role: 'assistant',
          content: _isParamHint(errText)
              ? 'tool:${call.name} 提示需要补充参数（错误：$errText）。'
                  '请优先考虑用其它工具获取该参数（如 geo_ip 提供用户城市），'
                  '或从用户上下文推断；无法获得时向用户询问，不要编造。'
              : 'tool:${call.name} result=错误: $errText',
        ),
      );
      // 可观测性：工具调用失败（含耗时）
      tracer?.trace(
        'react.tool_call',
        data: <String, dynamic>{
          'serviceId': call.name,
          'ok': false,
          'elapsedMs': sw.elapsedMilliseconds,
          'error': e.toString(),
        },
      );
      return null;
    }
  }

  /// 收集流为完整文本，逐 chunk 检查取消（流式打字期间可 stopGeneration）。
  static Future<String> _collectStreamCancellable(
    Stream<String> stream,
    CancellationToken? cancelToken,
  ) async {
    final buf = StringBuffer();
    await for (final chunk in stream) {
      cancelToken?.throwIfCanceled();
      buf.write(chunk);
    }
    return buf.toString();
  }

  /// CR-03：persona systemPrompt 复述检测与区域标准化（2026-08-31 ~ 09-01）。
  ///
  /// 本地弱模型可能把 system 消息原文（「【人设】【说话方式】…」）完整复述进
  /// 回答。**区域标准化**思路：system prompt 由多个「【标题】」区域组成
  /// （人设/说话方式/参考对话…），复述通常从某个区域标题开始照抄原文。据此：
  /// - 判定：回答是否以 system prompt 的显著前缀锚开头（快速判定复述）；
  /// - 恢复：从「首个出现区域标题」开始剥离 system 原文，**保留其后真实的
  ///   最终回答**——而非一刀切整体降级。
  ///
  /// 公开供 [AssistantChatSkill]（legacy 文本路径）与 ReAct 收敛路径复用。
  static const int kLeakAnchorLength = 12;

  static bool isSystemPromptLeak(String answer, String systemPrompt) {
    final trimmed = answer.trim();
    if (trimmed.isEmpty) return false;
    final prompt = systemPrompt.trim();
    if (prompt.length < 4) return false;
    // 锚取 min(12, prompt 长度)，避免越界；「【人设】\n你是一个…」前缀锚
    // 足够独特，正常回答不会恰好以 system prompt 原文开头。
    final anchorLen = prompt.length < kLeakAnchorLength
        ? prompt.length
        : kLeakAnchorLength;
    return trimmed.startsWith(prompt.substring(0, anchorLen));
  }

  /// 实时中段复述检测（CR-04 修订，2026-09-01）：累积文本中出现**任一完整
  /// system 区域原文**（标题+内容，复用 [_splitPromptSections] 切分）→ 判定
  /// 模型开始逐区域照抄 system，供纯文本轮透传循环**实时截断**。
  ///
  /// 与 [containsSystemPromptSections]（≥2 区域，判别式路径完整后验）不同：
  /// 本方法**单个完整区域即命中**——纯文本轮是逐 chunk 透传，命中越早截断
  /// 越早、泄漏窗口越小（首个区域，数十字符）。正常回答引用「【人设】」标题
  /// 但不复述内容不命中（标题单独出现 ≠ 完整区域原文）。
  static bool _containsAnySystemSection(
    String accumulated,
    String systemPrompt,
  ) {
    if (accumulated.isEmpty) return false;
    final sections = _splitPromptSections(systemPrompt.trim());
    for (final section in sections) {
      if (accumulated.contains(section)) return true;
    }
    return false;
  }

  /// CR-04 中段复述判定（2026-09-01）：前缀锚（[isSystemPromptLeak]）只覆盖
  /// 「回答以 system prompt 原文开头」的复述；若模型先输出正常前缀（如
  /// 「好的！\n」）再照抄 system 区域，前缀锚漏判 → 复述原样泄漏。
  ///
  /// 此处检查回答中是否出现 **≥2 个不同的 system 区域原文**（复用
  /// [_splitPromptSections] 的「【标题】」切分）。**仅用于完整文本后验**
  /// （判别式收敛 / legacy 流结束），不用于流式首块判别（短 chunk 不含完整
  /// 区域）。单区域标题出现不判复述（用户可能正常引用「【人设】」一词）。
  static bool containsSystemPromptSections(
    String answer,
    String systemPrompt,
  ) {
    final trimmed = answer.trim();
    if (trimmed.isEmpty) return false;
    final sections = _splitPromptSections(systemPrompt.trim());
    if (sections.length < 2) return false;
    var hits = 0;
    for (final section in sections) {
      if (trimmed.contains(section)) {
        hits++;
        if (hits >= 2) return true;
      }
    }
    return false;
  }

  /// CR-03 区域标准化：剥离回答中复述的 system prompt 区域，返回剩余最终结果。
  ///
  /// 策略：system prompt 的「【标题】」区域在回答中重复出现即为复述——从回答
  /// 中**移除所有与 system prompt 原文逐段匹配的区域**（按「【…】」标题切分
  /// 比对），剩余即模型自己的最终回答。返回 `null` 表示剥离后为空（纯复述，
  /// 无真实内容可恢复），调用方降级为提示重试。
  ///
  /// 相比「整体降级」的收益：模型先复述 system 又给出真实回答时，能恢复出
  /// 真实回答而不是丢弃整个输出（如「…（复述）…最终：哦！无聊的时候最适合…」）。
  static String? stripSystemPromptLeak(String answer, String systemPrompt) {
    final trimmed = answer.trim();
    if (trimmed.isEmpty) return null;
    final prompt = systemPrompt.trim();
    if (prompt.isEmpty) return trimmed;

    // 按「【标题】」切分 system prompt 为区域（保留标题本身作匹配单元）。
    final sections = _splitPromptSections(prompt);
    if (sections.isEmpty) {
      // 无结构标题（异常 prompt）：退回前缀剥离。
      return trimmed.startsWith(prompt)
          ? (trimmed.length > prompt.length
              ? trimmed.substring(prompt.length).trim()
              : null)
          : trimmed;
    }

    // 逐段在回答中查找并移除（保留顺序无关，先大段后小段防重叠误删）。
    var rest = trimmed;
    for (final section in sections) {
      rest = rest.replaceAll(section, '').replaceAll('\n\n\n', '\n\n');
    }
    rest = rest
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
    return rest.isEmpty ? null : rest;
  }

  /// 按「【标题】」将 prompt 切分为区域（含标题行的完整段落）。
  ///
  /// 匹配 `【...】` 标题到下一个标题（或末尾）的整段原文；无标题时返回空。
  /// 例：「【人设】\n…\n【说话方式】\n…」→ ['【人设】\n…', '【说话方式】\n…']。
  static List<String> _splitPromptSections(String prompt) {
    final titles = RegExp(r'【[^】]+】').allMatches(prompt).toList();
    if (titles.isEmpty) return const [];
    final sections = <String>[];
    for (var i = 0; i < titles.length; i++) {
      final start = titles[i].start;
      final end = (i + 1 < titles.length) ? titles[i + 1].start : prompt.length;
      sections.add(prompt.substring(start, end).trim());
    }
    return sections;
  }

  /// Synthesizer 收敛产出（local 判别式收敛用，可实时拦截）。
  ///
  /// 对模型最终 [answer] 做忠实度校验：
  /// - **通过**（`_grounding.isGrounded`）→ 打 `react.answer` 审计事件，返回原答案；
  /// - **不通过**（明显未基于工具结果 / 编造 / 漏转述）→ 打 `react.answer` 事件
  ///   （`groundingPass=false`），返回**降级提示文本**，不把可能胡编的答案抛给用户。
  ///
  /// [results] 为本轮已执行工具的结构化结果；空列表时 [GroundingChecker] 短路
  /// 视为忠实（纯文本轮不误拦）。
  String _synthesizeConverged(String answer, List<ToolResult> results) {
    final pass = _grounding.isGrounded(answer, results);
    _tracer.trace(
      'react.answer',
      data: <String, dynamic>{
        'text': answer,
        'tools': results.map((r) => r.name).toList(),
        'groundingPass': pass,
        'isLocal': true,
      },
    );
    if (pass) return answer;
    return '（提示：回答未完整基于工具调用结果，可能遗漏或编造了信息，'
        '请结合上方工具返回核实。）';
  }

  /// Synthesizer 收敛引导注入（cloud 打字机收敛轮用）。
  ///
  /// [collectedResults] 非空（本轮执行过工具）时，把 [_synthesizeGuidance]
  /// 注入到 [systemSlotIndex]（0）处作为 system 消息，引导模型逐项转述工具
  /// 结果、不编造。仅作 system 文本注入，**不新增 schema 约束**（不破坏打字机）。
  /// 已在引导内容中则跳过（避免多轮重复堆积）。
  static void _injectSynthesizeGuidance(
    List<ChatMessage> messages,
    List<ToolResult> collectedResults, {
    int systemSlotIndex = 0,
  }) {
    if (collectedResults.isEmpty) return;
    if (messages.isNotEmpty &&
        messages[systemSlotIndex].role == 'system' &&
        messages[systemSlotIndex].content.contains(_synthesizeGuidance)) {
      return;
    }
    messages.insert(
      systemSlotIndex,
      const ChatMessage(role: 'system', content: _synthesizeGuidance),
    );
  }

  /// 写入用户消息并刷新易失记忆——委托 [conversation.recordUserMessage]。
  ///
  /// 落盘由 [InSessionMemoryStore] 内部经 [AssistantSessionRepo] 单源完成
  /// （禁止双源漂移）。
  Future<AssistantSessionMessage> recordUserMessage({
    required AssistantSessionMessage message,
  }) =>
      conversation.recordUserMessage(message: message);

  /// 写入助手消息并刷新易失记忆（[toolEnriched] 为工具回填后的最终内容）。
  ///
  /// 委托 [conversation.recordAssistantMessage]；落盘由
  /// [InSessionMemoryStore] 内部经 [AssistantSessionRepo] 单源完成。
  Future<AssistantSessionMessage> recordAssistantMessage({
    required AssistantSessionMessage message,
    String? toolEnriched,
  }) =>
      conversation.recordAssistantMessage(
        message: message,
        toolEnriched: toolEnriched,
      );
}
