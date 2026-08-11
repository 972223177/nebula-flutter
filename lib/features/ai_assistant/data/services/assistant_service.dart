import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:llamadart/llamadart.dart';

import 'dart:convert' show jsonEncode;
import 'package:nebula_flutter/core/services/llm/core/skill_context_deps.dart'
    show AgentTracer, CancellationToken;
import 'package:nebula_flutter/core/services/llm/function_calling/llm_tool_adapter.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/nebula_service.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/nebula_service_registry.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/nebula_tool_provider.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/tool_selector.dart';
import 'package:nebula_flutter/core/services/llm/model_manager.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_model_controller.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/core/services/llm/rag/context_window_manager.dart';
import 'package:nebula_flutter/core/services/llm/rag/retriever.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';
import 'package:nebula_flutter/features/ai_assistant/data/memory/in_session_memory_store.dart';
import 'package:nebula_flutter/features/ai_assistant/data/models/assistant_session_model.dart';
import 'package:nebula_flutter/features/ai_assistant/data/repositories/assistant_session_repo.dart';
import 'package:nebula_flutter/features/ai_assistant/data/models/character_role.dart';
import 'package:nebula_flutter/core/services/llm/external/external_query_repository.dart';
import 'package:nebula_flutter/features/ai_assistant/data/services/llm_context_builder.dart';

/// 工具调用参数（从助手回复中的标记解析得到）。
///
/// 例如 `[WEATHER:北京]` → [AssistantToolCall(name: 'weather', args: '北京')]。
class AssistantToolCall {
  const AssistantToolCall({required this.name, required this.args});

  final String name;
  final String args;

  @override
  String toString() => 'AssistantToolCall($name: $args)';
}

/// 单个 Agent 工具的抽象（Agent Skill 框架）。
///
/// 服务在助手回复中扫描 `[NAME:args]` 形式的标记，调用对应工具的
/// [execute]，将结果回填。T11 的 Approval / Tracer 可在 [execute]
/// 外层包裹实现审批与埋点，本抽象保持与具体后端无关、可注入测试。
abstract class AssistantTool {
  /// 工具名（大写，对应标记前缀），如 `weather` / `search`。
  String get name;

  /// 解析标记参数。默认取冒号后整段；可被子类覆写（如 JSON 参数）。
  AssistantToolCall parse(String rawArgs) =>
      AssistantToolCall(name: name, args: rawArgs);

  /// 执行工具，返回回填给模型的文本结果（不含标记本身）。
  ///
  /// 失败应返回可读的错误说明而非抛异常，避免中断整条回复处理。
  Future<String> execute(String args);
}

/// 外部服务工具：天气 / 搜索（复用 [ExternalServiceGateway]）。
///
/// 标记语法沿用历史约定：`[WEATHER:city]` / `[SEARCH:query]`，工具名统一大写
/// （与标记一致）。[ExternalServiceGateway] 失败时返回 null/空串，本工具统一
/// 包装为可读提示，避免模型拿到空结果误判。
class ExternalServiceTool implements AssistantTool {
  ExternalServiceTool(this._repo, this._markerName);

  final ExternalServiceGateway _repo;

  /// 大写标记名（如 'WEATHER' / 'SEARCH'），同时作为注册表 key。
  final String _markerName;

  @override
  String get name => _markerName;

  @override
  AssistantToolCall parse(String rawArgs) =>
      AssistantToolCall(name: name, args: rawArgs);

  @override
  Future<String> execute(String args) async {
    final arg = args.trim();
    if (arg.isEmpty) return '[$_markerName: 缺少参数]';
    try {
      switch (_markerName) {
        case 'WEATHER':
          final out = await _repo.queryWeather(arg);
          return out ?? '[$_markerName: 查询失败]';
        case 'SEARCH':
          final out = await _repo.webSearch(arg);
          // WR-01：webSearch 契约「null 表示查询失败、''（code 1600 配额耗尽）表示
          // 配额提示」。空串非 null，须显式处理避免静默吞掉配额告警（D-02 零破坏：
          // 只改工具展示层，不改 ExternalServiceGateway 的 null/'' 返回契约）。
          if (out == null) return '[$_markerName: 查询失败]';
          if (out.isEmpty) return '[$_markerName: 免费配额已用完，请稍后再试]';
          return out;
        default:
          return '[$_markerName: 未注册]';
      }
    } catch (e) {
      return '[$_markerName 调用失败: $e]';
    }
  }
}

/// 工具注册表：名称 → 工具。
class ToolRegistry {
  ToolRegistry([Iterable<AssistantTool> tools = const []])
      : _tools = {for (final t in tools) t.name: t};

  final Map<String, AssistantTool> _tools;

  /// 注册 / 覆盖一个工具。
  void register(AssistantTool tool) => _tools[tool.name] = tool;

  /// 是否已注册某工具（用于助手提示中声明可用能力）。
  bool has(String name) => _tools.containsKey(name);

  AssistantTool? operator [](String name) => _tools[name];

  /// 已注册工具名列表（大写），供构造系统提示能力声明。
  List<String> get names => _tools.keys.toList();
}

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
    required this.modelManager,
    required this.sessionRepo,
    required this.externalRepo,
    ContextWindowManager? contextWindowManager,
    ToolRegistry? tools,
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
        contextWindow = contextWindowManager ??
            ContextWindowManager(ContextWindowConfig(hardCap: hardCapTokens)),
        // 系统提示声明的天气/搜索能力（[WEATHER:]/[SEARCH:] 标记）必须对应
        // 注册的工具，否则模型吐出的标记永不被解析回填（WR-01）。默认注册
        // weather/search 两个外部服务工具；调用方可传 tools: 覆盖/扩展。
        tools = tools ??
            ToolRegistry([
              ExternalServiceTool(externalRepo, 'WEATHER'),
              ExternalServiceTool(externalRepo, 'SEARCH'),
            ]);

  /// 人格 / k-shot / 系统提示构建（复用既有能力边界/天气技能/守卫文本）。
  final LlmContextBuilder contextBuilder;

  /// 语义 + 关键词双通道检索。
  final RagRetriever retriever;

  /// 易失会话记忆（最近窗口）。
  final InSessionMemoryStore memoryStore;

  /// 推理引擎（流式生成由调用方驱动，本服务只负责构造上下文）。
  final LlmModelController modelManager;

  /// 会话持久化（落盘 SSOT）。
  final AssistantSessionStore sessionRepo;

  /// 外部服务（天气 / 搜索 Agent 工具后端）。
  final ExternalServiceGateway externalRepo;

  /// 无状态分层预算装配器。
  final ContextWindowManager contextWindow;

  /// Agent 工具注册表（默认空，由外部注册 weather/search 等）。
  final ToolRegistry tools;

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

  /// ReAct 循环最大轮数（Guardrail「ReAct 10 轮」）。
  static const int reactMaxTurns = 10;

  /// 同一工具调用（tool + 参数签名）连续失败阈值（通用收敛，Guardrail）。
  /// 任一外部服务（weather/web_search/...）的同一调用（tool+相同参数）连续失败
  /// 达此阈值 → 强制收敛（不再回填让模型重试），避免弱模型对确定性失败反复
  /// 重试同一调用而跑满 [reactMaxTurns]。临时性失败（网络抖动）给 1 次重试机会。
  static const int reactMaxToolFailures = 2;

  /// 通用工具使用引导（方案 A：prompt 事前引导，不特判任何服务）。
  ///
  /// 注入 ReAct 工具清单 system 消息，让模型在填参时主动考虑参数补充途径，
  /// 而非缺参时编造值或直接空参调用：优先看其它可用工具能否提供（如 geo_ip
  /// 可定位用户城市），再考虑用户上下文，都拿不到才如实说明缺失。
  static const String _reactToolGuidance =
      '工具使用引导：若某工具缺少其参数，先判断能否用其它工具获取（如 geo_ip '
      '可提供用户城市），或从用户已提供的信息/对话上下文推断；无法获得时如实'
      '说明缺失，不要编造参数。';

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

  /// 是否把 [text] 判定为「垃圾收敛文本」（UAT 02-1/02-2 BLOCKER-01/04）。
  ///
  /// 本地弱模型在工具结果回填后（`outputSchema=null`、无 GBNF 约束）自由输出，
  /// 有时不生成最终回答，而是复述工具结果消息（`tool:weather result=...`）或
  /// 输出残缺/完整工具 JSON（`query:"Nebula"`、`{"tool":...}`）。这些都会被
  /// [LLMToolAdapter.parseToolCalls] 解析为空 tool_calls，若直接当作收敛文本
  /// `yield` 给 UI，用户会看到垃圾内容。此函数保守识别这些工具协议特征，
  /// 避免误伤正常文本回复：
  /// - `tool:<id> result=...`：复述工具结果回填消息
  /// - 含 `{"tool"` / `"tool"`：输出（残缺/完整）工具调用 JSON
  ///
  /// 命中时由 ReAct 回填引导让模型重新组织最终回答，而非当作收敛产出。
  static bool _isGarbageConvergence(String text) {
    final t = text.trim();
    if (t.isEmpty) return true;
    // 工具结果回填消息复述：`tool:<serviceId> result=...`
    if (t.startsWith('tool:')) return true;
    // 工具调用 JSON（残缺或完整，但未被 parseToolCalls 正确解析）。
    // 仅匹配对象/键特征，避免误伤正文提到"工具"的普通回复。
    if (t.contains('{"tool') || t.contains('"tool"')) return true;
    // 工具参数 key 打头（如 `query: Nebula 是什么？`）：弱模型把用户输入
    // 或工具参数 key 当回复输出（BLOCKER-02 兜底，GBNF 失效时常见）。匹配
    // 行首/文本开头的 `key:`（英文 key + 半角冒号）——正常中文回复以中文
    // 开头、用全角冒号，不会命中。覆盖常见 NebulaService 参数名。
    final paramKeyLead = RegExp(
      r'^\s*(query|q|city|search|keyword|text|prompt|input|message)\s*[:：]',
      caseSensitive: false,
    );
    if (paramKeyLead.hasMatch(t)) return true;
    // 残缺 JSON 键值对片段（如 `query:"Nebula"`、`"key": value`）：弱模型
    // 被截断/自由输出时遗留的工具 JSON 残片。用正则匹配 `key:` 后紧跟
    // 字符串/数组/对象的 JSON 结构特征；中文全角冒号（`：`）不匹配，
    // 降低误伤自然语言回复。
    final jsonKeyVal = RegExp(r'[A-Za-z_][\w]*\s*:\s*["\[{]');
    if (jsonKeyVal.hasMatch(t)) return true;
    return false;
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

  /// 由 [AssistantPersona] 桥接构造 [CharacterRole]，复用既有系统提示组装。
  CharacterRole _toCharacterRole(AssistantPersona persona) => CharacterRole(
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

  /// 延续意图正则：用户说这些词时意图是"延续上一话题"，而非新问题。
  ///
  /// 只匹配独立短词（避免误伤正常长句里的"继续"），并覆盖高频口语变体
  /// （"继续啊/接着呢/往下讲/再来说说"等）。命中后走意图状态机注入
  /// [_lastTopic] 状态槽，不依赖 recent 是否被 token 裁剪（架构级缓解，见下）。
  static final RegExp _continuationPattern = RegExp(
    r'^(下一个|再来一个|换一个|换条|别的|下一条|再一个|再讲|再来|继续|接着|'
    r'还有吗|还有没|就这些吗|那再来说说|下个笑话|再来点|继续啊|继续呢|'
    r'接着呢|往下讲|再来说说|还有呢|然后呢|然后|别的呢|其他的呢|多来点|'
    r'再多点|再来|多讲几个|继续继续)$',
  );

  /// 会话内最近一次非延续 user 意图（状态槽，架构级延续的核心）。
  ///
  /// 由调用方在记录每条 user 消息时经 [trackTopic] 写入：非延续 query 更新该槽，
  /// 延续 query 复用该槽（不清空），从而把「上一话题」从「recent 是否被 token 裁剪」
  /// 中解耦出来——即便上下文预算把旧对话裁掉，状态槽仍保留最近意图，任意延续表达
  /// 都能复用，无需枚举词表堵漏。
  String _lastTopic = '';

  /// 记录一条 user 意图到状态槽（供延续意图复用）。
  ///
  /// [query] 为延续意图时不更新槽（保持上一话题）；否则更新为当前 query。
  /// 应在用户消息落盘/入窗口时调用，保证槽始终指向「最近一次实质性问题」。
  void trackTopic(String query) {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return;
    if (_continuationPattern.hasMatch(trimmed)) return; // 延续意图，保留上一话题
    _lastTopic = trimmed;
  }

  /// 当前会话最近一次实质 user 意图（状态槽，测试 / 可观测用）。
  @visibleForTesting
  String get lastTopic => _lastTopic;

  /// 判断 [query] 是否为延续意图（独立短词命中延续词表）。
  bool isContinuation(String query) =>
      _continuationPattern.hasMatch(query.trim());

  /// 归一化延续指令（架构级缓解 0.5B 小模型"下一个"不延续，替代堵 prompt 漏洞）。
  ///
  /// 用户 query 是延续意图时，从状态槽 [_lastTopic] 提取上一轮 user 意图，
  /// 明确告诉模型"延续上一话题，不要反问"，把跨轮意图推断从模型转移到代码。
  /// [history] 保留仅作兜底（状态槽为空时从 history 倒数第二条 user 推导）；
  /// 若两者都无上一话题则原样返回 query，不强制延续。
  ///
  /// 相比纯词表方案：状态槽由 [trackTopic] 在每次实质 user 消息时维护，不依赖
  /// recent 是否被 token 裁剪，因此"继续/接着/然后呢"等任意延续表达都能复用
  /// 最近话题，无需反复发版补词。
  String normalizeContinuation(
    String query,
    List<AssistantSessionMessage> history,
  ) {
    final trimmed = query.trim();
    if (trimmed.isEmpty || !_continuationPattern.hasMatch(trimmed)) {
      return query; // 非延续意图，原样
    }
    // 优先用状态槽；为空时兜底从 history 倒数第二条 user 推导。
    var topic = _lastTopic.trim();
    if (topic.isEmpty) {
      final userMsgs =
          history.where((m) => m.role == AssistantMessageRole.user).toList();
      if (userMsgs.length >= 2) {
        topic = userMsgs[userMsgs.length - 2].content.trim();
      }
    }
    if (topic.isEmpty) return query; // 首轮无上一话题
    return '继续上一话题。你上一轮用户说的是："$topic"，请延续这个话题'
        '（如话题是冷笑话就再讲一个，是故事就继续往下讲），直接回答，'
        '不要反问用户要什么、不要重新开始自我介绍。';
  }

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

  /// 扫描助手回复中的工具标记并执行，回填结果。
  ///
  /// 返回替换后的文本（标记 `[NAME:args]` → 工具结果）。无工具或无标记时
  /// 原样返回。未知工具名保留原标记并追加 `[工具未注册]` 提示，不静默吞掉。
  ///
  /// **ReAct 启用时 no-op**：当 `isReactEnabled` 为 true 时，工具调用由
  /// ReAct 循环（`processMessageStream`）的动态 `NebulaService` 取代，
  /// legacy `[WEATHER:]/[SEARCH:]` 标记不再产生，此方法直接返回原文。
  Future<String> runTools(String assistantReply) async {
    if (isReactEnabled) return assistantReply;
    if (tools.names.isEmpty) return assistantReply;
    // 匹配 [NAME:args]，NAME 为大写字母/下划线。
    final pattern = RegExp(r'\[([A-Z_]+):([^\]]*)\]');
    final matches = pattern.allMatches(assistantReply).toList();
    if (matches.isEmpty) return assistantReply;

    var result = assistantReply;
    for (final m in matches) {
      final name = m.group(1)!;
      final args = m.group(2)!;
      final tool = tools[name];
      final marker = m.group(0)!;
      if (tool == null) {
        result = result.replaceFirst(marker, '$marker [工具未注册: $name]');
        continue;
      }
      final call = tool.parse(args);
      final out = await tool.execute(call.args);
      result = result.replaceFirst(marker, out);
    }
    return result;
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

    final messages = <ChatMessage>[
      ChatMessage(role: 'user', content: userQuery),
    ];

    // system 消息只注入一次，后续轮更新（移除旧的后插入新的），避免重复。
    const systemSlotIndex = 0;

    var lastFailureMessage = '';
    var convergedByFailure = false;
    final Map<String, int> toolFailures = {};
    // 重试同一调用达阈值即收敛，避免 ReAct 跑满上限。
    // 不针对具体服务——任一外部服务确定性失败（参数值无效/服务不可用）反复
    // 通用收敛状态：同一调用（tool+参数签名）连续失败计数，跨轮累加。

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
      final callSchema = _buildToolCallSchema(selected);
      // 关键：仅首轮（尚无工具结果回填）用 GBNF 强约束输出工具调用 JSON。
      // 一旦任一工具结果（content 以 `tool:` 开头）已回填，后续轮次模型须能
      // 自由输出最终文本回复收敛——若每轮都注入 `{"tool":...,"arguments":...}`
      // 的硬 grammar（本地 LlamadartRuntime 转 GBNF 注入采样层），模型被强制
      // 永远输出工具调用、无法产出文本，即使外部服务调用成功也会跑满
      // [reactMaxTurns] 上限并回滚为「（已达到工具调用上限，未收敛）」。
      final hasToolResult = messages.any((m) => m.content.startsWith('tool:'));
      final stream = runtime.generate(
        messages: messages,
        outputSchema: hasToolResult ? null : callSchema,
        temp: 0.3,
        maxTokens: 256,
      );

      // 3. 流式收集：逐 chunk 累积（供 parseToolCalls 判断），同时每 chunk 检查
      //    取消（流式打字期间可 stopGeneration）。
      final text = await _collectStreamCancellable(stream, cancelToken);

      // 4. 解析 tool_use（单次解析，非法 JSON 直接当空 tool_calls 处理）
      final calls = await adapter.parseToolCalls(
        Stream<String>.fromIterable([text]),
        outputSchema: callSchema ?? const SchemaObject(properties: {}),
      );
      if (calls.isEmpty) {
        // 收敛：无工具调用，流式产出最终回复文本。
        // 但须过滤「垃圾收敛」：本地弱模型在工具结果回填后（无 GBNF 约束）
        // 可能复述工具结果消息（`tool:weather result=...`）或输出残缺工具
        // JSON（`query:"Nebula"`），这些被 parseToolCalls 判空后若直接 yield
        // 会泄漏到 UI（UAT 02-1/02-2 BLOCKER-01/04）。命中时回填引导重试
        // （受 [reactMaxTurns] 保护），而非当作最终回复。
        // 仅当已有工具结果回填（hasToolResult）时才启用垃圾检测，避免误伤
        // 纯文本对话（无工具调用）时模型的自然语言回复。
        if (!hasToolResult || !_isGarbageConvergence(text)) {
          yield text;
          return;
        }
        messages.add(
          const ChatMessage(
            role: 'assistant',
            content: '您输出了工具调用格式而非最终回答。'
                '请基于已获得的工具结果，用自然语言直接对用户的问题给出'
                '最终回答，不要输出工具调用 JSON。',
          ),
        );
      }

      // 5. 执行每个工具调用（Approval + callService，单 tool 失败隔离）。
      //    注意：calls 为空（垃圾收敛）时 for 自然不迭代，本段无副作用。
      //    垃圾收敛已回填引导，下一轮重试。
      for (final call in calls) {
        cancelToken?.throwIfCanceled();
        final sw = Stopwatch()..start();
        try {
          final result = await provider.executeToolCall(call);
          // 方案 B：通用补参引导。工具结果若命中"提示补参"语义词（如
          // weather 缺 city 返回"未指定城市"），回填通用引导而非原样结果，
          // 让模型转向其它工具（如 geo_ip）或询问用户补充参数，避免弱模型
          // 反复用空参重试同一调用。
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
          tracer.trace(
            'react.tool_call',
            data: <String, dynamic>{
              'serviceId': call.name,
              'ok': true,
              'elapsedMs': sw.elapsedMilliseconds,
            },
          );
        } catch (e) {
          // 单 tool 失败隔离 + 通用收敛：同一调用（tool+参数签名）连续失败达
          // [reactMaxToolFailures] → 强制收敛，不再回填让模型重试。解决弱模型
          // 对确定性失败（参数值无效/服务不可用）反复重试同一调用导致 ReAct
          // 跑满 [reactMaxTurns] 的问题；对任意外部服务通用（不特判服务）。
          final sigKey = jsonEncode([call.name, call.arguments]);
          toolFailures[sigKey] = (toolFailures[sigKey] ?? 0) + 1;
          if (toolFailures[sigKey]! >= reactMaxToolFailures) {
            convergedByFailure = true;
            lastFailureMessage = '服务「${call.name}」调用失败：$e';
            break; // 跳出 for 工具循环，直接收敛（不再进入下一轮）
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
          tracer.trace(
            'react.tool_call',
            data: <String, dynamic>{
              'serviceId': call.name,
              'ok': false,
              'elapsedMs': sw.elapsedMilliseconds,
              'error': e.toString(),
            },
          );
        }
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
    CancellationToken? cancelToken,
    AgentTracer? reactTracer,
  }) async {
    final buffer = StringBuffer();
    await for (final chunk in processMessageStream(
      userQuery,
      cancelToken: cancelToken,
      reactTracer: reactTracer,
    )) {
      buffer.write(chunk);
    }
    return buffer.toString();
  }

  /// 构造工具调用 envelope schema（CR-02）：约束 Local runtime 输出
  /// `{"tool":"<id>","arguments":{...}}`（GBNF），tool 枚举当前注入的服务 id。
  /// 无可用服务时返回 null（不约束，直接文本回复）。
  static SchemaNode? _buildToolCallSchema(List<NebulaService> services) {
    // 根治：让 `arguments` 用候选服务真实的 inputSchema（而非硬编码空对象），
    // 配合 [SchemaToGrammar] 的 required 强制，从采样层杜绝弱模型在必填参数时
    // 仍输出 `arguments:{}`（旧实现导致 weather 缺 city → call_service 反复
    // 失败 → ReAct 跑满 10 轮上限，见 2026-08-09 诊断）。
    //
    // 每个候选服务构造独立 envelope `{tool:<该服务>, arguments:<其inputSchema>}`：
    // - 单服务：直接返回该 envelope（tool 枚举单一值，arguments 强制必填参数）。
    // - 多服务：用 [SchemaUnion] 组合各 envelope，模型选哪个分支就走哪个分支的
    //   参数约束（tool 经单值枚举自动固定为该服务）。
    // - inputSchemaUnsupported 的服务（inputSchema 含 array/ref 等）无法可靠
    //   GBNF/校验，跳过；全部跳过则返回 null（退化为非约束文本回复）。
    //   注意：必须用「仅 input」的 inputSchemaUnsupported 而非合并的
    //   schemaUnsupported —— outputSchema 含 array（如 web_search 的 `items`）
    //   不影响工具调用轮的 GBNF（该轮只约束 inputSchema 的 `arguments`），
    //   若用 schemaUnsupported 会把这类服务错误排除，导致全程 GBNF 失效、
    //   弱模型自由输出垃圾（BLOCKER-02，2026-08-11）。
    final usable = services
        .where((s) => !s.inputSchemaUnsupported)
        .toList(growable: false);
    if (usable.isEmpty) return null;

    // 单个候选 envelope：`{ "tool":<单值枚举>, "arguments":<inputSchema> }`。
    SchemaObject envelopeFor(NebulaService s) => SchemaObject(
          properties: {
            'tool': SchemaField(
              SchemaEnum([s.serviceId]),
              required: true,
            ),
            'arguments': SchemaField(
              s.inputSchema,
              required: true,
            ),
          },
          required: ['tool', 'arguments'],
        );

    final envelopes = [for (final s in usable) envelopeFor(s)];
    if (envelopes.length == 1) return envelopes.first;
    return SchemaUnion(envelopes);
  }

  /// 把工具定义列表编码为注入提示文本。
  static String _encodeTools(List<Map<String, dynamic>> toolDefs) =>
      toolDefs.map((t) => t['prompt'] ?? t.toString()).join('\n');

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

  /// 写入用户消息并刷新易失记忆。
  ///
  /// 落盘由 [memoryStore.append] 内部经 [sessionRepo] 单源完成
  /// （[InSessionMemoryStore] 已与 [sessionRepo] 绑定，禁止双源漂移）。
  Future<AssistantSessionMessage> recordUserMessage({
    required AssistantSessionMessage message,
  }) async {
    await memoryStore.append(message);
    return message;
  }

  /// 写入助手消息并刷新易失记忆（[toolEnriched] 为工具回填后的最终内容）。
  ///
  /// 落盘由 [memoryStore.append] 内部经 [sessionRepo] 单源完成。
  Future<AssistantSessionMessage> recordAssistantMessage({
    required AssistantSessionMessage message,
    String? toolEnriched,
  }) async {
    final finalMsg = toolEnriched != null && toolEnriched != message.content
        ? AssistantSessionMessage(
            id: message.id,
            userId: message.userId,
            sessionId: message.sessionId,
            role: message.role,
            content: toolEnriched,
            tokenCount: estimateTokens(toolEnriched),
            createdAt: message.createdAt,
          )
        : message;
    await memoryStore.append(finalMsg);
    return finalMsg;
  }
}
