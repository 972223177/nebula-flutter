// AssistantService.processMessage ReAct 循环单测（Phase 10，FC-05 / AC6 / AC8 / AC9）。
//
// 覆盖：ReAct 循环收敛、10 轮终止、单 tool 失败隔离、Approval 集成、零发版、消毒。
//
// 命令铁律：本项目统一用 `flutter test`（禁止 `dart test`）。
library;

import 'package:fixnum/fixnum.dart' as fixnum;
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/error/app_exceptions.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec.dart';
import 'package:nebula_flutter/core/services/llm/approval/approval_manager.dart';
import 'package:nebula_flutter/core/services/llm/core/skill_context_deps.dart'
    show AgentTracer;
import 'package:nebula_flutter/core/services/llm/external/external_query_repository.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/llm_tool_adapter.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/local_tool_adapter.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/nebula_service.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/nebula_service_registry.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/nebula_tool_provider.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/tool_selector.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/core/services/llm/rag/retriever.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/tool_definition.dart';
import 'package:nebula_flutter/features/ai_assistant/data/memory/in_session_memory_store.dart';
import 'package:nebula_flutter/features/ai_assistant/data/models/assistant_session_model.dart';
import 'package:nebula_flutter/features/ai_assistant/data/models/character_role.dart';
import 'package:nebula_flutter/features/ai_assistant/data/services/assistant_service.dart';
import 'package:nebula_flutter/features/ai_assistant/data/services/llm_context_builder.dart';
import 'package:nebula_flutter/generated/nebula/external/external_service.pb.dart';

class _FakeRepo extends ExternalQueryRepository {
  _FakeRepo() : super(_NoopCodec());
  List<Tool> tools = [];
  String resultJson = '{"formatted":"结果"}';
  int callServiceCount = 0;

  @override
  Future<ListToolsResult> listTools({
    String? category,
    bool onlyAvailable = false,
    List<String>? names,
    String? searchKeyword,
  }) async => ListToolsResult(
    tools: tools,
    cacheTtlSeconds: fixnum.Int64(300),
    versionHash: 'v1',
  );

  @override
  Future<CallToolResult> callTool(String name, String arguments) async {
    callServiceCount++;
    return CallToolResult(resultJson: resultJson, isError: false);
  }
}

class _NoopCodec implements GrpcCodec {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Tool _descriptor({String id = 'web_search'}) => Tool(
  name: id,
  title: '搜索',
  description: '搜索互联网',
  category: 'search',
  inputSchema: '{"type":"object"}',
  outputSchema: '{"type":"object","properties":{"formatted":{"type":"string"}}}',
  riskLevel: RiskLevel.LOW,
  version: '1.0.0',
  requiresUserConsent: false,
);

/// Fake LLMToolAdapter：按生成序列返回可控 parseToolCalls 结果。
///
/// [toolCallTurns] 为「返回工具调用的轮次」；首轮返回其中的 tool calls，后续
/// 轮次返回空（收敛）。模拟「首轮模型输出工具调用 → 执行 → 次轮输出文本收敛」。
/// extends 以继承默认 parseReActStep（空→ReActFinish，非空→ReActAction）。
class _FakeAdapter extends LLMToolAdapter {
  final List<ToolCall> toolCallTurns;
  int parseCount = 0;
  _FakeAdapter(this.toolCallTurns);

  @override
  List<Map<String, dynamic>> toProviderTools(List<NebulaService> services) => [
    {'prompt': '工具：${services.map((s) => s.skillId).join(',')}'},
  ];

  @override
  Future<List<ToolCall>> parseToolCalls(
    Stream<String> response, {
    required SchemaNode outputSchema,
  }) async {
    await response.forEach((_) {});
    final turn = parseCount;
    parseCount++;
    if (turn == 0) return toolCallTurns;
    return const [];
  }

  @override
  ToolResultMessage formatToolResult(ToolCall call, ToolResult result) =>
      ToolResultMessage(toolName: call.name, output: result.output);
}

/// Fake ToolSelector：返回全部服务。
class _AllSelector implements ToolSelector {
  @override
  List<NebulaService> select(List<NebulaService> services, String userIntent,
      {int topK = 5}) => services;
}

/// Fake ToolSelector：始终返回空（纯文本轮，不注入工具）。
class _EmptySelector implements ToolSelector {
  @override
  List<NebulaService> select(List<NebulaService> services, String userIntent,
      {int topK = 5}) => const [];
}

/// Fake LlmRuntime：按生成序列返回可控 Stream。
class _FakeRuntime implements LlmRuntime {
  final List<Stream<String>> responses;
  int generateCount = 0;
  _FakeRuntime(this.responses);

  @override
  bool get isLocal => true;

  @override
  void setTools(List<Map<String, dynamic>> tools) {
    // 本地弱模型 no-op：忽略 tools 走 GBNF（Phase 10 原生 fc 仅云端生效）。
  }

  @override
  Stream<String> generate({
    required List<ChatMessage> messages,
    SchemaNode? outputSchema,
    int maxTokens = 256,
    double temp = 0.3,
    double penalty = 1.2,
  }) {
    final idx = generateCount < responses.length ? generateCount : responses.length - 1;
    generateCount++;
    return responses[idx];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  // 2026-08-15 上下文回归：ReAct 路径应注入历史对话，模型才能联系上文。
  test('ReAct 应注入历史上下文（排除当前 user，避免重复）', () async {
    final repo = _FakeRepo()..tools = [_descriptor()];
    final registry = NebulaServiceRegistry(repo);
    final provider = NebulaToolProvider(
      registry: registry,
      approval: ApprovalManager(dialogHandler: (_) async => const ApprovalApproved()),
      repo: repo,
    );
    final adapter = _FakeAdapter(const []);
    final runtime = _MessageRecordingRuntime([
      Stream<String>.fromIterable(['你好，我记得你说过喜欢猫']),
    ]);
    final now = DateTime.now().millisecondsSinceEpoch;
    final history = <AssistantSessionMessage>[
      // 上一轮 user + assistant（应注入）。
      const AssistantSessionMessage(
        id: 'h1',
        userId: 'u',
        sessionId: 's',
        role: AssistantMessageRole.user,
        content: '我喜欢猫',
        tokenCount: 5,
        createdAt: 0,
      ),
      const AssistantSessionMessage(
        id: 'h2',
        userId: 'u',
        sessionId: 's',
        role: AssistantMessageRole.assistant,
        content: '好的，你喜欢猫',
        tokenCount: 6,
        createdAt: 1,
      ),
      // 当前 user（sendMessage 已 recordUserMessage，应被排除，不重复注入）。
      AssistantSessionMessage(
        id: 'cur',
        userId: 'u',
        sessionId: 's',
        role: AssistantMessageRole.user,
        content: '你还记得我喜欢什么吗',
        tokenCount: 5,
        createdAt: now,
      ),
    ];
    final service = AssistantService(
      contextBuilder: _ctxBuilder(),
      retriever: _retriever(),
      memoryStore: _Memory(history: history),
      toolProvider: provider,
      toolAdapter: adapter,
      serviceRegistry: registry,
      toolSelector: _AllSelector(),
      llmRuntime: runtime,
    );

    await service.processMessage('你还记得我喜欢什么吗');
    // 记录第一轮 generate 收到的完整 messages（后续轮 ReAct 循环会追加 tool/
    // 回填消息，故只看第 0 轮初始注入）。
    final firstTurn = runtime.messageLogs[0];
    final userMsgs = firstTurn.where((m) => m.role == 'user').toList();
    final assistantMsgs = firstTurn.where((m) => m.role == 'assistant').toList();
    // 历史 user「我喜欢猫」+ 当前 user 应各出现一次（当前 user 只注入一次）。
    expect(userMsgs.map((m) => m.content), contains('我喜欢猫'));
    expect(userMsgs.map((m) => m.content), contains('你还记得我喜欢什么吗'));
    expect(
      userMsgs.where((m) => m.content == '你还记得我喜欢什么吗').length,
      1,
      reason: '当前 user 不应重复注入',
    );
    // 历史 assistant「好的，你喜欢猫」应注入。
    expect(assistantMsgs.map((m) => m.content), contains('好的，你喜欢猫'));
  });

  // 人格桥接（2026-08-31）：ReAct 装配后 persona.systemPrompt 必须注入 system 槽 0，
  // 使内置人格说话方式在工具管线中生效（此前 ReAct 路径 systemPrompt:''，人格丢失）。
  test('ReAct 应注入 persona systemPrompt（人格桥接，槽 0）', () async {
    final repo = _FakeRepo()..tools = [_descriptor()];
    final registry = NebulaServiceRegistry(repo);
    final provider = NebulaToolProvider(
      registry: registry,
      approval: ApprovalManager(dialogHandler: (_) async => const ApprovalApproved()),
      repo: repo,
    );
    final adapter = _FakeAdapter(const []);
    final runtime = _MessageRecordingRuntime([
      Stream<String>.fromIterable(['你好']),
    ]);
    const persona = AssistantPersona(
      id: 'builtin_default',
      userId: '0',
      name: '默认',
      description: '友好、乐于助人的聊天伙伴',
      systemPrompt: '你是一个友好、乐于助人的聊天伙伴。',
      avatarEmoji: '🤖',
      isBuiltin: true,
      createdAt: 0,
      maxTokens: 2048,
    );
    final service = AssistantService(
      contextBuilder: _ctxBuilder(),
      retriever: _retriever(),
      memoryStore: _memory(),
      toolProvider: provider,
      toolAdapter: adapter,
      serviceRegistry: registry,
      toolSelector: _AllSelector(),
      llmRuntime: runtime,
    );

    await service.processMessage('你好', persona: persona);
    final firstTurn = runtime.messageLogs[0];
    final systemMsgs = firstTurn.where((m) => m.role == 'system').toList();
    // 槽 0 = persona systemPrompt（persona 原文在前 + 组装后缀），工具定义在
    // persona 之后。CR-05 后假 ctxBuilder 对齐生产「persona 在前」顺序，组装
    // 证据改断言边界后缀（【人设】标题属于 persona 内容而非组装特征）。
    expect(systemMsgs, isNotEmpty, reason: 'ReAct 应注入 persona system 消息');
    expect(systemMsgs.first.content, contains('友好、乐于助人的聊天伙伴'),
        reason: 'persona.systemPrompt 应桥接进 ReAct system 槽 0');
    expect(systemMsgs.first.content, contains('【边界】能力声明'),
        reason: '应经 buildSystemPrompt 组装（persona 内容 + 边界后缀）');
  });

  // 2026-08-15 上下文压缩回归：历史 token 超 recentBudget 时应被预算裁剪。
  test('ReAct 历史注入应预算裁剪（长历史不撑爆窗口）', () async {
    final repo = _FakeRepo()..tools = [_descriptor()];
    final registry = NebulaServiceRegistry(repo);
    final provider = NebulaToolProvider(
      registry: registry,
      approval: ApprovalManager(dialogHandler: (_) async => const ApprovalApproved()),
      repo: repo,
    );
    final adapter = _FakeAdapter(const []);
    final runtime = _MessageRecordingRuntime([
      Stream<String>.fromIterable(['你好']),
    ]);
    // 构造超预算历史：recentBudget=2400，这里给 6 条 * 500 token = 3000（应裁剪掉最旧的）。
    final history = <AssistantSessionMessage>[
      for (var i = 0; i < 6; i++)
        AssistantSessionMessage(
          id: 'h$i',
          userId: 'u',
          sessionId: 's',
          role: AssistantMessageRole.user,
          content: '第$i条历史消息',
          tokenCount: 500,
          createdAt: i,
        ),
      // 当前 user（recent 最后一条，应被排除不重复注入）。
      const AssistantSessionMessage(
        id: 'cur',
        userId: 'u',
        sessionId: 's',
        role: AssistantMessageRole.user,
        content: '当前问题',
        tokenCount: 10,
        createdAt: 100,
      ),
    ];
    final service = AssistantService(
      contextBuilder: _ctxBuilder(),
      retriever: _retriever(),
      memoryStore: _Memory(history: history),
      toolProvider: provider,
      toolAdapter: adapter,
      serviceRegistry: registry,
      toolSelector: _AllSelector(),
      llmRuntime: runtime,
    );

    await service.processMessage('当前问题');
    final firstTurn = runtime.messageLogs[0];
    final injected = firstTurn
        .where((m) => m.role != 'system')
        .where((m) => m.content != '当前问题')
        .toList();
    // 预算裁剪：6 条历史 * 500 token = 3000，recentBudget=2400 下从最新往最旧
    // 填，只保留最新约 4~5 条（2400/500），最旧的历史被裁剪掉。
    expect(injected.any((m) => m.content == '第0条历史消息'), isFalse,
        reason: '最旧历史应被预算裁剪（token 超 recentBudget）');
    expect(injected.length, lessThan(6),
        reason: '超预算历史应被裁剪，不全量注入');
  });

  // 收敛场景：首次生成返回纯文本（无工具调用）
  test('ReAct 收敛：无工具调用直接返回文本（FC-05）', () async {
    final repo = _FakeRepo()..tools = [_descriptor()];
    final registry = NebulaServiceRegistry(repo);
    final provider = NebulaToolProvider(
      registry: registry,
      approval: ApprovalManager(dialogHandler: (_) async => const ApprovalApproved()),
      repo: repo,
    );
    final adapter = _FakeAdapter(const []);
    final runtime = _FakeRuntime([Stream<String>.fromIterable(['今天天气不错'])]);

    final service = AssistantService(
      contextBuilder: _ctxBuilder(),
      retriever: _retriever(),
      memoryStore: _memory(),
      toolProvider: provider,
      toolAdapter: adapter,
      serviceRegistry: registry,
      toolSelector: _AllSelector(),
      llmRuntime: runtime,
    );

    final result = await service.processMessage('天气怎么样');
    expect(result, '今天天气不错');
  });

  // 工具调用场景：首轮返回工具调用 JSON → 执行 → 次轮收敛
  test('ReAct 工具调用 + 收敛（FC-05）', () async {
    final repo = _FakeRepo()
      ..tools = [_descriptor()]
      // Synthesizer：工具结果与收敛文本呼应（grounding 通过，避免误拦机制测试）。
      ..resultJson = '{"formatted":"搜索到：AI 新闻"}';
    final registry = NebulaServiceRegistry(repo);
    final provider = NebulaToolProvider(
      registry: registry,
      approval: ApprovalManager(dialogHandler: (_) async => const ApprovalApproved()),
      repo: repo,
    );
    final adapter = _FakeAdapter([
      const ToolCall(name: 'web_search', arguments: {'query': 'AI'}),
    ]);
    final runtime = _FakeRuntime([
      Stream<String>.fromIterable(['{"tool":"svc_web_search","arguments":{"query":"AI"}}']),
      Stream<String>.fromIterable(['搜索到：AI 新闻']),
    ]);

    final service = AssistantService(
      contextBuilder: _ctxBuilder(),
      retriever: _retriever(),
      memoryStore: _memory(),
      toolProvider: provider,
      toolAdapter: adapter,
      serviceRegistry: registry,
      toolSelector: _AllSelector(),
      llmRuntime: runtime,
    );

    final result = await service.processMessage('搜索AI');
    expect(result, '搜索到：AI 新闻');
    expect(repo.callServiceCount, greaterThan(0));
  });

  // 2026-08-11 Phase C 判别式回归：工具调用成功后，收敛轮也用判别式 schema
  // （type:finish）做 GBNF 约束（不再 outputSchema=null），模型输出
  // `{"type":"finish","text":"..."}` 收敛。全程 GBNF 根治弱模型自由输出垃圾。
  test('ReAct 判别式：工具调用后收敛轮仍带 GBNF 约束（Phase C）', () async {
    // Synthesizer：工具结果与收敛文本呼应（grounding 通过，避免误拦机制测试）。
    final repo = _FakeRepo()
      ..tools = [_descriptor()]
      ..resultJson = '{"formatted":"搜索到：AI 新闻"}';
    final registry = NebulaServiceRegistry(repo);
    final provider = NebulaToolProvider(
      registry: registry,
      approval: ApprovalManager(dialogHandler: (_) async => const ApprovalApproved()),
      repo: repo,
    );
    final runtime = _SchemaRecordingRuntime([
      // 轮0：action（调用工具）
      Stream<String>.fromIterable(
          ['{"type":"action","tool":"web_search","arguments":{"query":"AI"}}']),
      // 轮1：finish（收敛，判别式）
      Stream<String>.fromIterable(
          ['{"type":"finish","text":"搜索到：AI 新闻"}']),
    ]);

    final service = AssistantService(
      contextBuilder: _ctxBuilder(),
      retriever: _retriever(),
      memoryStore: _memory(),
      toolProvider: provider,
      toolAdapter: const LocalToolAdapter(),
      serviceRegistry: registry,
      toolSelector: _AllSelector(),
      llmRuntime: runtime,
    );

    final result = await service.processMessage('搜索AI');
    expect(result, '搜索到：AI 新闻',
        reason: '工具成功后应能通过 finish 判别式文本收敛');
    expect(repo.callServiceCount, greaterThan(0), reason: '外部服务应被成功调用');
    // Phase C：全程判别式 schema（action 轮 + finish 轮）都有 GBNF 约束。
    expect(runtime.schemas.first, isNotNull, reason: 'action 轮应带判别式 schema');
    expect(runtime.schemas.skip(1).every((s) => s != null), isTrue,
        reason: '收敛轮（finish）也应带判别式 schema，而非 outputSchema=null');
  });

  // AI-SPEC §7 可观测性：ReAct 链路发 react.turn / react.tool_call trace 事件
  test('ReAct 埋点：react.turn 与 react.tool_call 事件被 tracer 记录（AI-SPEC §7）', () async {
    final tracer = _RecordingTracer();
    final repo = _FakeRepo()..tools = [_descriptor()];
    final registry = NebulaServiceRegistry(repo);
    final provider = NebulaToolProvider(
      registry: registry,
      approval: ApprovalManager(dialogHandler: (_) async => const ApprovalApproved()),
      repo: repo,
    );
    final adapter = _FakeAdapter([
      const ToolCall(name: 'web_search', arguments: {'query': 'AI'}),
    ]);
    final runtime = _FakeRuntime([
      Stream<String>.fromIterable(['{"tool":"svc_web_search","arguments":{"query":"AI"}}']),
      Stream<String>.fromIterable(['搜索到：AI 新闻']),
    ]);

    final service = AssistantService(
      contextBuilder: _ctxBuilder(),
      retriever: _retriever(),
      memoryStore: _memory(),
      tracer: tracer,
      toolProvider: provider,
      toolAdapter: adapter,
      serviceRegistry: registry,
      toolSelector: _AllSelector(),
      llmRuntime: runtime,
    );

    await service.processMessage('搜索AI');

    expect(tracer.events['react.turn'], isNotNull, reason: '每轮应发 react.turn');
    final toolCall = tracer.events['react.tool_call'];
    expect(toolCall, isNotNull, reason: '工具调用应发 react.tool_call');
    expect(toolCall!['serviceId'], 'web_search', reason: '记录被调用服务');
    expect(toolCall['ok'], true, reason: '成功工具调用 ok=true');
  });

  // 10 轮终止：adapter 每轮都返回 tool call，循环不收敛 → 达 10 轮强制终止
  test('ReAct 10 轮硬上限：不收敛时强制终止回滚文本（FC-05 / Guardrail）', () async {
    final repo = _FakeRepo()..tools = [_descriptor()];
    final registry = NebulaServiceRegistry(repo);
    final provider = NebulaToolProvider(
      registry: registry,
      approval: ApprovalManager(dialogHandler: (_) async => const ApprovalApproved()),
      repo: repo,
    );
    // adapter 每轮都返回 tool call（永不收敛）
    final adapter = _NonConvergingAdapter();
    final runtime = _FakeRuntime([
      for (var i = 0; i < 15; i++)
        Stream<String>.fromIterable(['{"tool":"svc_web_search","arguments":{}}']),
    ]);

    final service = AssistantService(
      contextBuilder: _ctxBuilder(),
      retriever: _retriever(),
      memoryStore: _memory(),
      toolProvider: provider,
      toolAdapter: adapter,
      serviceRegistry: registry,
      toolSelector: _AllSelector(),
      llmRuntime: runtime,
    );

    final result = await service.processMessage('搜索');
    expect(result, contains('上限'), reason: '10 轮不收敛应强制终止');
  });

  // 失败收敛（2026-08-10 通用方案）：同一调用（tool+参数）连续失败达阈值即
  // 提前收敛，不再空转 ReAct 跑满 10 轮。对任意外部服务通用（不特判服务），
  // 解决弱模型对确定性失败（参数值无效/服务不可用）反复重试同一调用的问题。
  test('ReAct 失败收敛：同一调用连续失败达阈值即收敛（通用 Guardrail）', () async {
    final repo = _FailingRepo()..tools = [_descriptor()];
    final registry = NebulaServiceRegistry(repo);
    final provider = NebulaToolProvider(
      registry: registry,
      approval: ApprovalManager(dialogHandler: (_) async => const ApprovalApproved()),
      repo: repo,
    );
    // adapter 每轮返回同一 tool call（web_search），FailingRepo 每轮抛错。
    final adapter = _NonConvergingAdapter();
    final tracer = _RecordingTracer();
    final runtime = _FakeRuntime([
      for (var i = 0; i < 8; i++)
        Stream<String>.fromIterable(['{"tool":"svc_web_search","arguments":{}}']),
    ]);

    final service = AssistantService(
      contextBuilder: _ctxBuilder(),
      retriever: _retriever(),
      memoryStore: _memory(),
      toolProvider: provider,
      toolAdapter: adapter,
      serviceRegistry: registry,
      toolSelector: _AllSelector(),
      llmRuntime: runtime,
      tracer: tracer,
    );

    final result = await service.processMessage('搜索');
    // 失败 2 次后收敛（非 10 轮上限），带错误说明。
    expect(result, contains('服务「web_search」调用失败'),
        reason: '同一调用连续失败应提前收敛并带错误说明');
    expect(result, isNot(contains('上限')),
        reason: '确定性失败应收敛，不应走到 10 轮硬上限');
    expect(tracer.events['react.converge'], isNotNull,
        reason: '收敛应发 react.converge 事件（reason=tool_failure）');
    expect(tracer.events['react.converge']!['reason'], 'tool_failure',
        reason: '收敛原因应为 tool_failure');
  });

  // 单 tool 失败隔离：callService 抛错不中断整轮，错误回填后继续
  test('ReAct 单 tool 失败隔离：错误回填不中断（FC-05 / AC7）', () async {
    final repo = _FailingRepo()..tools = [_descriptor()];
    final registry = NebulaServiceRegistry(repo);
    final provider = NebulaToolProvider(
      registry: registry,
      approval: ApprovalManager(dialogHandler: (_) async => const ApprovalApproved()),
      repo: repo,
    );
    final adapter = _FakeAdapter([
      const ToolCall(name: 'web_search', arguments: {'query': 'AI'}),
    ]);
    final runtime = _FakeRuntime([
      Stream<String>.fromIterable(['{"tool":"svc_web_search","arguments":{}}']),
      Stream<String>.fromIterable(['搜索失败后给出建议']),
    ]);

    final service = AssistantService(
      contextBuilder: _ctxBuilder(),
      retriever: _retriever(),
      memoryStore: _memory(),
      toolProvider: provider,
      toolAdapter: adapter,
      serviceRegistry: registry,
      toolSelector: _AllSelector(),
      llmRuntime: runtime,
    );

    final result = await service.processMessage('搜索');
    expect(result, '搜索失败后给出建议', reason: '单 tool 失败应隔离并继续收敛');
  });

  // Approval 集成：high risk 服务触发 dialogHandler（AC6）
  test('ReAct Approval 集成：high risk 服务触发审批（AC6）', () async {
    final repo = _FakeRepo()..tools = [_descriptor()];
    final registry = NebulaServiceRegistry(repo);
    var dialogCount = 0;
    final provider = NebulaToolProvider(
      registry: registry,
      approval: ApprovalManager(
        dialogHandler: (call) async {
          dialogCount++;
          return const ApprovalApproved();
        },
      ),
      repo: repo,
    );
    final adapter = _FakeAdapter([
      const ToolCall(name: 'web_search', arguments: {'query': 'x'}),
    ]);
    final runtime = _FakeRuntime([
      Stream<String>.fromIterable(['{"tool":"svc_web_search","arguments":{}}']),
      Stream<String>.fromIterable(['结果']),
    ]);

    final service = AssistantService(
      contextBuilder: _ctxBuilder(),
      retriever: _retriever(),
      memoryStore: _memory(),
      toolProvider: provider,
      toolAdapter: adapter,
      serviceRegistry: registry,
      toolSelector: _AllSelector(),
      llmRuntime: runtime,
    );

    // high risk 服务：descriptor 改 HIGH 触发审批
    repo.tools = [_descriptor()];
    // 修改 riskLevel 为 HIGH 需要重建 registry 的服务；此处用 low（默认免审），
    // 但通过 requiresUserConsent 构造验证 Approval 触发
    final consentDescriptor = Tool(
      name: 'web_search',
      title: '搜索',
      description: '搜索互联网',
      category: 'search',
      inputSchema: '{"type":"object"}',
      outputSchema: '{"type":"object"}',
      riskLevel: RiskLevel.LOW,
      version: '1.0.0',
      requiresUserConsent: true, // 强制审批
    );
    repo.tools = [consentDescriptor];
    await service.processMessage('搜索');
    expect(dialogCount, greaterThan(0), reason: 'requiresUserConsent 服务应触发审批');
  });

  // AC8 零发版：registry 动态发现新服务
  test('ReAct AC8 零发版：registry 动态发现新服务并调用（AC8）', () async {
    // Synthesizer：工具结果与收敛文本呼应（grounding 通过）。
    final repo = _FakeRepo()
      ..tools = [_descriptor(), _descriptor(id: 'weather')]
      ..resultJson = '{"formatted":"天气：晴"}';
    final registry = NebulaServiceRegistry(repo);
    final provider = NebulaToolProvider(
      registry: registry,
      approval: ApprovalManager(dialogHandler: (_) async => const ApprovalApproved()),
      repo: repo,
    );
    final adapter = _FakeAdapter([
      const ToolCall(name: 'weather', arguments: {'city': '北京'}),
    ]);
    final runtime = _FakeRuntime([
      Stream<String>.fromIterable(['{"tool":"svc_weather","arguments":{"city":"北京"}}']),
      Stream<String>.fromIterable(['天气：晴']),
    ]);

    final service = AssistantService(
      contextBuilder: _ctxBuilder(),
      retriever: _retriever(),
      memoryStore: _memory(),
      toolProvider: provider,
      toolAdapter: adapter,
      serviceRegistry: registry,
      toolSelector: _AllSelector(),
      llmRuntime: runtime,
    );

    final result = await service.processMessage('北京天气');
    expect(result, '天气：晴');
    expect(repo.callServiceCount, greaterThan(0), reason: '新服务应被动态发现并调用');
  });

  // UAT 02-2 BLOCKER-04 回归：工具结果回填后，弱模型复述工具消息
  // （`tool:weather result=...`）被 parseToolCalls 判空，若直接当收敛文本 yield
  // 会泄漏到 UI。修复：垃圾收敛检测命中后回填引导重试，而非当作最终回复。
  // 场景：轮0 action 调用工具并回填 → 轮1 复述工具消息（垃圾）→ 轮2 finish 收敛。
  // Phase C：LocalToolAdapter 判别式解析把 `tool:weather result=...` 判 invalid。
  test('ReAct 判别式：工具结果消息复述判 invalid 重试（BLOCKER-04）', () async {
    // Synthesizer：工具结果与收敛文本呼应（grounding 通过）。
    final repo = _FakeRepo()
      ..tools = [_descriptor(id: 'weather')]
      ..resultJson = '{"formatted":"北京今日 28°C，天气晴朗。"}';
    final registry = NebulaServiceRegistry(repo);
    final provider = NebulaToolProvider(
      registry: registry,
      approval: ApprovalManager(dialogHandler: (_) async => const ApprovalApproved()),
      repo: repo,
    );
    final runtime = _FakeRuntime([
      // 轮0：action 调用工具 → 执行成功并回填 tool:weather
      Stream<String>.fromIterable(
          ['{"type":"action","tool":"weather","arguments":{"city":"北京"}}']),
      // 轮1：复述工具结果消息（非法判别式）→ ReActInvalid → 重试
      Stream<String>.fromIterable(['tool:weather result={city:"北京"}']),
      // 轮2：finish 收敛
      Stream<String>.fromIterable(
          ['{"type":"finish","text":"北京今日 28°C，天气晴朗。"}']),
    ]);

    final service = AssistantService(
      contextBuilder: _ctxBuilder(),
      retriever: _retriever(),
      memoryStore: _memory(),
      toolProvider: provider,
      toolAdapter: const LocalToolAdapter(),
      serviceRegistry: registry,
      toolSelector: _AllSelector(),
      llmRuntime: runtime,
    );

    final result = await service.processMessage('北京天气');
    expect(result, '北京今日 28°C，天气晴朗。',
        reason: '工具消息复述应判 invalid 重试，而非直接当最终回复');
  });

  // UAT 02-1 BLOCKER-01 回归：弱模型输出残缺工具 JSON（`query:"Nebula"`），
  // LocalToolAdapter 判别式解析判定 ReActInvalid，重试后收敛。Phase C 用判别式
  // schema（type:finish/action）替代 `_isGarbageConvergence` 正则补丁。
  test('ReAct 判别式：残缺工具 JSON 判 invalid 重试（BLOCKER-01）', () async {
    // Synthesizer：工具结果与收敛文本呼应（grounding 通过）。
    final repo = _FakeRepo()
      ..tools = [_descriptor()]
      ..resultJson = '{"formatted":"Nebula 是宇宙中的气体尘埃云。"}';
    final registry = NebulaServiceRegistry(repo);
    final provider = NebulaToolProvider(
      registry: registry,
      approval: ApprovalManager(dialogHandler: (_) async => const ApprovalApproved()),
      repo: repo,
    );
    final runtime = _FakeRuntime([
      // 轮0：action 调用工具 → 执行成功并回填 tool:web_search
      Stream<String>.fromIterable(
          ['{"type":"action","tool":"web_search","arguments":{"query":"Nebula"}}']),
      // 轮1：残缺工具 JSON（非法判别式）→ ReActInvalid → 重试
      Stream<String>.fromIterable(['query:"Nebula"']),
      // 轮2：finish 收敛
      Stream<String>.fromIterable(
          ['{"type":"finish","text":"Nebula 是宇宙中的气体尘埃云。"}']),
    ]);

    final service = AssistantService(
      contextBuilder: _ctxBuilder(),
      retriever: _retriever(),
      memoryStore: _memory(),
      toolProvider: provider,
      toolAdapter: const LocalToolAdapter(),
      serviceRegistry: registry,
      toolSelector: _AllSelector(),
      llmRuntime: runtime,
    );

    final result = await service.processMessage('搜索Nebula');
    expect(result, 'Nebula 是宇宙中的气体尘埃云。',
        reason: '残缺工具 JSON 应判 invalid 重试，而非直接当最终回复');
  });

  // UAT 02-2 BLOCKER-02 兜底：弱模型把用户输入当工具参数 key 输出
  // （`query: Nebula 是什么？`），LocalToolAdapter 判别式解析判 invalid 重试。
  test('ReAct 判别式：工具参数 key 打头判 invalid 重试（BLOCKER-02 兜底）',
      () async {
    // Synthesizer：工具结果与收敛文本呼应（grounding 通过）。
    final repo = _FakeRepo()
      ..tools = [_descriptor()]
      ..resultJson = '{"formatted":"Nebula 是宇宙中的气体尘埃云。"}';
    final registry = NebulaServiceRegistry(repo);
    final provider = NebulaToolProvider(
      registry: registry,
      approval: ApprovalManager(dialogHandler: (_) async => const ApprovalApproved()),
      repo: repo,
    );
    final runtime = _FakeRuntime([
      // 轮0：action 调用工具 → 回填 tool:web_search
      Stream<String>.fromIterable(
          ['{"type":"action","tool":"web_search","arguments":{"query":"Nebula"}}']),
      // 轮1：工具参数 key 打头（非法判别式）→ ReActInvalid → 重试
      Stream<String>.fromIterable(['query: Nebula 是什么？']),
      // 轮2：finish 收敛
      Stream<String>.fromIterable(
          ['{"type":"finish","text":"Nebula 是宇宙中的气体尘埃云。"}']),
    ]);

    final service = AssistantService(
      contextBuilder: _ctxBuilder(),
      retriever: _retriever(),
      memoryStore: _memory(),
      toolProvider: provider,
      toolAdapter: const LocalToolAdapter(),
      serviceRegistry: registry,
      toolSelector: _AllSelector(),
      llmRuntime: runtime,
    );

    final result = await service.processMessage('搜索Nebula');
    expect(result, 'Nebula 是宇宙中的气体尘埃云。',
        reason: '工具参数 key 打头的输出不应直接当作最终回复，应重试后输出正常回答');
  });

  // 纯文本对话（无工具结果回填）时模型输出自然语言，不应被垃圾检测误伤。
  test('ReAct 垃圾收敛过滤：无工具回填时自然语言回复不误伤', () async {
    final repo = _FakeRepo()..tools = [_descriptor()];
    final registry = NebulaServiceRegistry(repo);
    final provider = NebulaToolProvider(
      registry: registry,
      approval: ApprovalManager(dialogHandler: (_) async => const ApprovalApproved()),
      repo: repo,
    );
    final adapter = _FakeAdapter(const []);
    final runtime = _FakeRuntime([
      // 首轮即正常文本，无工具调用
      Stream<String>.fromIterable(['你好，我是你的 AI 助手。']),
    ]);

    final service = AssistantService(
      contextBuilder: _ctxBuilder(),
      retriever: _retriever(),
      memoryStore: _memory(),
      toolProvider: provider,
      toolAdapter: adapter,
      serviceRegistry: registry,
      toolSelector: _AllSelector(),
      llmRuntime: runtime,
    );

    final result = await service.processMessage('你好');
    expect(result, '你好，我是你的 AI 助手。',
        reason: '纯文本对话不应被垃圾收敛检测误伤');
  });

  // P1 B' 打字机回归：selector 未选中任何工具（纯文本轮）时，放弃判别式
  // schema，runtime.generate 逐 chunk 流式透传（非攒整段）。修复前收敛轮
  // 强制判别式 `{"type":"finish","text":"..."}`，需模型完整生成 JSON 才能
  // 解析出 text，整段生成完才 yield，UI 数秒 loading 无打字机。
  //
  // CR-04 修订（2026-09-01）：local 纯文本轮同样恢复裸透传（人格表现），
  // 泄漏治理靠「中段实时截断」（透传循环内累积文本区域检测）；本测试改用
  // 云端 runtime（_CloudSchemaRuntime）显式验证「无工具时逐 chunk 透传」
  // 语义对 cloud 保持——local 的同款行为由「中段截断」测试覆盖。
  test('ReAct 纯文本轮：无工具可选时逐 chunk 流式透传（打字机，B\'，cloud）',
      () async {
    final repo = _FakeRepo()..tools = [_descriptor()];
    final registry = NebulaServiceRegistry(repo);
    final provider = NebulaToolProvider(
      registry: registry,
      approval:
          ApprovalManager(dialogHandler: (_) async => const ApprovalApproved()),
      repo: repo,
    );
    final adapter = _FakeAdapter(const []);
    // 多 chunk 流（模拟 SSE 增量）：验证逐 chunk yield（打字机）而非整段一次。
    final runtime = _CloudSchemaRuntime([
      Stream<String>.fromIterable(['你', '好', '，', '今天天气不错']),
    ]);

    final service = AssistantService(
      contextBuilder: _ctxBuilder(),
      retriever: _retriever(),
      memoryStore: _memory(),
      toolProvider: provider,
      toolAdapter: adapter,
      serviceRegistry: registry,
      toolSelector: _EmptySelector(), // 无工具可选 -> 纯文本轮短路
      llmRuntime: runtime,
    );

    final chunks = <String>[];
    await for (final chunk
        in service.processMessageStream('今天天气怎么样')) {
      chunks.add(chunk);
    }
    expect(chunks, ['你', '好', '，', '今天天气不错'],
        reason: '纯文本轮应逐 chunk 流式透传（打字机），而非攒整段一次 yield');
  });

  // CR-02 回归（2026-08-31）：纯文本轮模型概率输出判别式 JSON
  // `{"type":"finish","text":"..."}` 时不得泄漏 JSON 外壳到 UI——
  // 首块前缀判别 fall through 到判别式安全网，由 parseReActStep 解包出 text。
  test('ReAct 纯文本轮：模型输出判别式 JSON 应解包不泄漏（CR-02）', () async {
    final repo = _FakeRepo()..tools = [_descriptor()];
    final registry = NebulaServiceRegistry(repo);
    final provider = NebulaToolProvider(
      registry: registry,
      approval:
          ApprovalManager(dialogHandler: (_) async => const ApprovalApproved()),
      repo: repo,
    );
    // 用真实 LocalToolAdapter（判别式解析会提取 finish 的 text 字段），
    // 对齐生产路径：fall through 后 finish-only schema + 判别式解析解包。
    final adapter = const LocalToolAdapter();
    // 首轮：模型输出判别式 JSON（首块以 `{` 开头）→ 前缀判别拦截，continue。
    // 次轮：convergenceAttempted=true → 走判别式路径（finish-only schema），
    // 模型输出同款 JSON → parseReActStep 解包 text。
    final runtime = _FakeRuntime([
      Stream<String>.fromIterable(['{"type":"finish","text":"你好，很高兴见到你！"}']),
      Stream<String>.fromIterable(['{"type":"finish","text":"你好，很高兴见到你！"}']),
    ]);

    final service = AssistantService(
      contextBuilder: _ctxBuilder(),
      retriever: _retriever(),
      memoryStore: _memory(),
      toolProvider: provider,
      toolAdapter: adapter,
      serviceRegistry: registry,
      toolSelector: _EmptySelector(), // 无工具可选 -> 纯文本轮短路
      llmRuntime: runtime,
    );

    final chunks = <String>[];
    await for (final chunk
        in service.processMessageStream('你好')) {
      chunks.add(chunk);
    }
    // 输出的必须是解包后的 text（你好，很高兴见到你！），而非 JSON 原文。
    final joined = chunks.join();
    expect(joined, contains('你好，很高兴见到你！'),
        reason: '判别式 JSON 应被解包，text 内容可达 UI');
    expect(joined, isNot(contains('{"type":"finish"')),
        reason: 'JSON 外壳不得泄漏到 UI（CR-02 根治）');
  });

  // CR-03 回归：纯文本轮模型复述 persona systemPrompt（「【人设】…」开头）时
  // 不得泄漏到 UI——首块前缀判别扩展「【」→ fall through 判别式安全网，由
  // isSystemPromptLeak 后验降级。
  test('ReAct 纯文本轮：persona systemPrompt 复述应被拦截不泄漏（CR-03）',
      () async {
    const systemPrompt = '''
【人设】
你是一个元气满满、像小太阳一样的朋友~ 说话带波浪线和 emoji。''';
    final repo = _FakeRepo()..tools = [_descriptor()];
    final registry = NebulaServiceRegistry(repo);
    final provider = NebulaToolProvider(
      registry: registry,
      approval:
          ApprovalManager(dialogHandler: (_) async => const ApprovalApproved()),
      repo: repo,
    );
    final adapter = const LocalToolAdapter();
    // 首轮：模型复述 system prompt（首块以「【」开头）→ 前缀判别拦截，continue。
    // 次轮：判别式路径（finish-only schema），模型再次复述 → isSystemPromptLeak
    // 后验降级为提示文本。判别式 JSON 的 text 须为合法 JSON 转义（\n 不能是
    // 原始换行，否则 SchemaParser/jsonDecode 失败判 ReActInvalid 跑满 10 轮）。
    final leakedJson =
        '{"type":"finish","text":"${systemPrompt.replaceAll('\n', '\\n')}"}';
    final runtime = _FakeRuntime([
      Stream<String>.fromIterable([systemPrompt]),
      Stream<String>.fromIterable([leakedJson]),
    ]);

    final service = AssistantService(
      contextBuilder: _ctxBuilder(),
      retriever: _retriever(),
      memoryStore: _memory(),
      toolProvider: provider,
      toolAdapter: adapter,
      serviceRegistry: registry,
      toolSelector: _EmptySelector(),
      llmRuntime: runtime,
    );

    final chunks = <String>[];
    await for (final chunk in service.processMessageStream(
      '你好',
      persona: const AssistantPersona(
        id: 'builtin_energetic',
        userId: '0',
        name: '元气',
        systemPrompt: systemPrompt,
        avatarEmoji: '💫',
        isBuiltin: true,
        createdAt: 0,
      ),
    )) {
      chunks.add(chunk);
    }
    final joined = chunks.join();
    expect(joined, isNot(contains('【人设】')),
        reason: 'persona systemPrompt 原文不得泄漏到 UI（CR-03 根治）');
    expect(joined, contains('复述'),
        reason: '应降级为提示文本（检测到系统提示被复述）');
  });

  // CR-04 兜底回归（2026-09-01）：纯文本轮首块为**判别式 JSON**（`{` 开头）时
  // fall through 判别式安全网（GBNF finish-only schema）→ 完整 text 后验剥离。
  // 本测试覆盖**中段复述**场景：text 里先有正常前缀（「好的！」）再照抄 system
  // 区域——前缀锚（isSystemPromptLeak）漏判，需 containsSystemPromptSections
  // （≥2 区域命中）兜底剥离恢复。local 自由文本透传的中段截断由下方
  // 「实时截断（CR-04 修订）」测试覆盖。
  test('ReAct 纯文本轮：判别式 JSON 中段复述 system 应剥离恢复（CR-04 兜底）',
      () async {
    const systemPrompt = '''
【人设】
你是一个元气满满、像小太阳一样的朋友~ 说话带波浪线和 emoji。
【说话方式】
- 每条回复至少用 1 个 emoji 或颜文字。''';
    final repo = _FakeRepo()..tools = [_descriptor()];
    final registry = NebulaServiceRegistry(repo);
    final provider = NebulaToolProvider(
      registry: registry,
      approval:
          ApprovalManager(dialogHandler: (_) async => const ApprovalApproved()),
      repo: repo,
    );
    final adapter = const LocalToolAdapter();
    // 模型输出判别式 JSON：text = 「好的！」前缀 + 完整复述 + 真实回答。
    // \n 须为 JSON 转义（否则 SchemaParser/jsonDecode 失败判 ReActInvalid）。
    final leakedText = '好的！\n$systemPrompt\n最终：哦！无聊的时候最适合开启'
        '新副本啦 ✨';
    final leakedJson =
        '{"type":"finish","text":"${leakedText.replaceAll('\n', '\\n')}"}';
    final runtime = _FakeRuntime([
      Stream<String>.fromIterable([leakedJson]),
    ]);

    final service = AssistantService(
      contextBuilder: _ctxBuilder(),
      retriever: _retriever(),
      memoryStore: _memory(),
      toolProvider: provider,
      toolAdapter: adapter,
      serviceRegistry: registry,
      toolSelector: _EmptySelector(),
      llmRuntime: runtime,
    );

    final chunks = <String>[];
    await for (final chunk in service.processMessageStream(
      '今天好无聊啊',
      persona: const AssistantPersona(
        id: 'builtin_energetic',
        userId: '0',
        name: '元气',
        systemPrompt: systemPrompt,
        avatarEmoji: '💫',
        isBuiltin: true,
        createdAt: 0,
      ),
    )) {
      chunks.add(chunk);
    }
    final joined = chunks.join();
    expect(joined, isNot(contains('【人设】')),
        reason: '中段复述的 system 区域不得泄漏到 UI（CR-04）');
    expect(joined, isNot(contains('【说话方式】')),
        reason: '中段复述的 system 区域不得泄漏到 UI（CR-04）');
    expect(joined, contains('哦！无聊的时候最适合开启新副本啦 ✨'),
        reason: '剥离复述后应恢复真实最终回答，而非整体降级');
    expect(joined, isNot(contains('{"type":"finish"')),
        reason: 'JSON 外壳不得泄漏到 UI');
  });

  // CR-04 修订（2026-09-01）：local 纯文本轮恢复自由文本透传（人格表现），
  // 泄漏治理改为**中段实时截断**——累积文本出现任一完整 system 区域原文即
  // 停止透传剩余（泄漏窗口 = 首个区域，且 chunk 粒度下通常整体拦截）。
  test('ReAct 本地纯文本轮：中段复述 system 应实时截断（CR-04 修订）',
      () async {
    const systemPrompt = '''
【人设】
你是一个元气满满、像小太阳一样的朋友~ 说话带波浪线和 emoji。
【说话方式】
- 每条回复至少用 1 个 emoji 或颜文字。''';
    final repo = _FakeRepo()..tools = [_descriptor()];
    final registry = NebulaServiceRegistry(repo);
    final provider = NebulaToolProvider(
      registry: registry,
      approval:
          ApprovalManager(dialogHandler: (_) async => const ApprovalApproved()),
      repo: repo,
    );
    final adapter = _FakeAdapter(const []);
    // 逐 chunk 自由文本：先输出正常前缀「好的！」，再逐区域照抄 system
    // （模拟「先废话后复述」——首块判别前缀锚漏判的场景）。
    final runtime = _FakeRuntime([
      Stream<String>.fromIterable([
        '好的！\n',
        '【人设】\n你是一个元气满满、像小太阳一样的朋友~ 说话带波浪线和 emoji。\n',
        '【说话方式】\n- 每条回复至少用 1 个 emoji 或颜文字。\n最终：哦！无聊的时候最适合开启新副本啦 ✨',
      ]),
    ]);

    final service = AssistantService(
      contextBuilder: _ctxBuilder(),
      retriever: _retriever(),
      memoryStore: _memory(),
      toolProvider: provider,
      toolAdapter: adapter,
      serviceRegistry: registry,
      toolSelector: _EmptySelector(),
      llmRuntime: runtime,
    );

    final chunks = <String>[];
    await for (final chunk in service.processMessageStream(
      '今天好无聊啊',
      persona: const AssistantPersona(
        id: 'builtin_energetic',
        userId: '0',
        name: '元气',
        systemPrompt: systemPrompt,
        avatarEmoji: '💫',
        isBuiltin: true,
        createdAt: 0,
      ),
    )) {
      chunks.add(chunk);
    }
    final joined = chunks.join();
    expect(joined, contains('好的！'),
        reason: '复述前的正常前缀应保留（不整体丢弃）');
    expect(joined, contains('检测到系统提示被复述'),
        reason: '中段复述应被截断并降级提示');
    expect(joined, isNot(contains('【说话方式】')),
        reason: '后续 system 区域不得泄漏（截断于首个区域命中）');
    expect(joined, isNot(contains('最终：哦！')),
        reason: '复述后的内容不得透传（截断剩余生成）');
  });

  // CR-03 精度修正（2026-09-01）：正常回答以「【」开头（用户要求「用【重要】
  // 标注」）不应被误判为 persona 复述——仅当首块与 persona systemPrompt 前
  // 12 字符锚匹配才拦截，否则逐 chunk 透传打字机。
  //
  // CR-04 修正（2026-09-01）：本地已禁用纯文本轮裸透传（走判别式），本测试
  // 改用云端 runtime 保留「cloud 正常回答逐 chunk 透传」语义。
  test('ReAct 纯文本轮：正常回答以【开头不被误拦（CR-03 精度，cloud）',
      () async {
    final repo = _FakeRepo()..tools = [_descriptor()];
    final registry = NebulaServiceRegistry(repo);
    final provider = NebulaToolProvider(
      registry: registry,
      approval:
          ApprovalManager(dialogHandler: (_) async => const ApprovalApproved()),
      repo: repo,
    );
    final adapter = _FakeAdapter(const []);
    final runtime = _CloudSchemaRuntime([
      // 首块「【重要】…」——不以 persona systemPrompt 原文开头，应透传。
      Stream<String>.fromIterable(['【重要】', '请注意安全']),
    ]);

    final service = AssistantService(
      contextBuilder: _ctxBuilder(),
      retriever: _retriever(),
      memoryStore: _memory(),
      toolProvider: provider,
      toolAdapter: adapter,
      serviceRegistry: registry,
      toolSelector: _EmptySelector(),
      llmRuntime: runtime,
    );

    final chunks = <String>[];
    await for (final chunk in service.processMessageStream(
      '用【重要】标注一下',
      persona: const AssistantPersona(
        id: 'builtin_energetic',
        userId: '0',
        name: '元气',
        systemPrompt: '''
【人设】
你是一个元气满满、像小太阳一样的朋友~ 说话带波浪线和 emoji。''',
        avatarEmoji: '💫',
        isBuiltin: true,
        createdAt: 0,
      ),
    )) {
      chunks.add(chunk);
    }
    expect(chunks, ['【重要】', '请注意安全'],
        reason: '正常回答以【开头应逐 chunk 透传（不误判为 persona 复述）');
  });

  // B' 与判别式共存的守卫：有工具轮仍走判别式 schema（GBNF 约束不被破坏）。
  test('ReAct 纯文本轮：有工具可选时仍走判别式（不受打字机短路影响）', () async {
    final repo = _FakeRepo()..tools = [_descriptor()];
    final registry = NebulaServiceRegistry(repo);
    final provider = NebulaToolProvider(
      registry: registry,
      approval:
          ApprovalManager(dialogHandler: (_) async => const ApprovalApproved()),
      repo: repo,
    );
    final adapter = _FakeAdapter(const []);
    final runtime = _FakeRuntime([
      // 有工具轮：模型输出判别式 finish 收敛（仍带 outputSchema 约束）
      Stream<String>.fromIterable(['{"type":"finish","text":"直接回答"}']),
    ]);

    final service = AssistantService(
      contextBuilder: _ctxBuilder(),
      retriever: _retriever(),
      memoryStore: _memory(),
      toolProvider: provider,
      toolAdapter: adapter,
      serviceRegistry: registry,
      toolSelector: _AllSelector(), // 有工具可选 -> 仍走判别式
      llmRuntime: runtime,
    );

    final result = await service.processMessage('搜索天气');
    // _FakeAdapter 用默认 parseReActStep（text 为 null），判别式 finish 收敛
    // 时 `yield step.text ?? text` 回退流收集原文。关键断言：走判别式一轮
    // 收敛（generateCount=1），未被纯文本短路拆成多轮。
    expect(result, contains('直接回答'),
        reason: '有工具轮收敛应产出 finish 判别式文本');
    expect(runtime.generateCount, 1,
        reason: '有工具轮不应被纯文本短路，仍应走判别式一轮收敛');
  });

  // 方案 A 云端收敛轮打字机：云端 runtime（isLocal=false）在工具调用后的收敛轮
  // 放弃判别式 JSON，模型输出自然语言并逐 chunk 流式透传 -- 真打字机。
  //
  // 问题：判别式收敛轮需模型完整生成 `{"type":"finish","text":"..."}` 才能
  // yield，且云端 SSE 因 `bufferText: tools||schema` 强制缓冲整包文本 --
  // 无逐 chunk 流式，UI 数秒 loading 无打字机。
  //
  // 方案 A：收敛轮 `setTools([])` + 不传 outputSchema（模型输出纯文本，
  // `bufferText=false` 逐 chunk yield）。首块前缀判别：非 `{` 开头则逐 chunk
  // 流式透传打字机；`{` 开头则走判别式安全网（不泄漏）。
  test('ReAct 云端收敛轮：工具调用后逐 chunk 流式透传（打字机，方案 A）', () async {
    final repo = _FakeRepo()..tools = [_descriptor()];
    final registry = NebulaServiceRegistry(repo);
    final provider = NebulaToolProvider(
      registry: registry,
      approval:
          ApprovalManager(dialogHandler: (_) async => const ApprovalApproved()),
      repo: repo,
    );
    final adapter = _FakeAdapter([
      const ToolCall(name: 'web_search', arguments: {'query': 'AI'}),
    ]);
    // 云端 runtime（isLocal=false）：轮0 工具调用 JSON，轮1 多 chunk 自由文本。
    final runtime = _CloudSchemaRuntime([
      Stream<String>.fromIterable(
          ['{"type":"action","tool":"web_search","arguments":{"query":"AI"}}']),
      Stream<String>.fromIterable(['深', '圳', '天', '气', '29度']),
    ]);

    final service = AssistantService(
      contextBuilder: _ctxBuilder(),
      retriever: _retriever(),
      memoryStore: _memory(),
      toolProvider: provider,
      toolAdapter: adapter,
      serviceRegistry: registry,
      toolSelector: _AllSelector(),
      llmRuntime: runtime,
    );

    final chunks = <String>[];
    await for (final chunk in service.processMessageStream('搜索天气')) {
      chunks.add(chunk);
    }
    // 关键断言：收敛轮逐 chunk 透传（打字机），而非判别式整段一次 yield。
    // 轮0 的 action JSON 被 _collectStreamCancellable 收集（不 yield 给 UI），
    // 轮1 的自由文本逐 chunk yield（方案 A 短路）。
    expect(chunks, ['深', '圳', '天', '气', '29度'],
        reason: '云端收敛轮应逐 chunk 流式透传（打字机），而非整段一次 yield');
    expect(runtime.generateCount, 2, reason: '应生成 2 轮（action + 收敛）');
    // 2026-08-29 修复：云端推理模型（DeepSeek R1 系）思考链吃 token，256 不够。
    // 云端轮应传 1024（_reactMaxTokens 按 isLocal 区分），而非硬编码 256。
    expect(runtime.maxTokensLog, everyElement(1024),
        reason: '云端 runtime 每轮 maxTokens 应为 1024（推理模型思考链余量）');
  });

  // 方案 A 守卫：云端收敛轮 outputSchema=null + tools 清空（短路验证）。
  test('ReAct 云端收敛轮：收敛轮 outputSchema=null + tools 清空（方案 A 短路验证）',
      () async {
    final repo = _FakeRepo()..tools = [_descriptor()];
    final registry = NebulaServiceRegistry(repo);
    final provider = NebulaToolProvider(
      registry: registry,
      approval:
          ApprovalManager(dialogHandler: (_) async => const ApprovalApproved()),
      repo: repo,
    );
    final adapter = _FakeAdapter([
      const ToolCall(name: 'web_search', arguments: {'query': 'AI'}),
    ]);
    final runtime = _CloudSchemaRuntime([
      Stream<String>.fromIterable(
          ['{"type":"action","tool":"web_search","arguments":{"query":"AI"}}']),
      Stream<String>.fromIterable(['搜索到：AI 新闻']),
    ]);

    final service = AssistantService(
      contextBuilder: _ctxBuilder(),
      retriever: _retriever(),
      memoryStore: _memory(),
      toolProvider: provider,
      toolAdapter: adapter,
      serviceRegistry: registry,
      toolSelector: _AllSelector(),
      llmRuntime: runtime,
    );

    await service.processMessage('搜索AI');

    // 轮0（action）：有 outputSchema（判别式 GBNF 约束）
    expect(runtime.schemas[0], isNotNull,
        reason: 'action 轮应带判别式 schema');
    // 轮1（收敛）：方案 A 短路 -- outputSchema=null（不注入 response_format）
    expect(runtime.schemas[1], isNull,
        reason: '云端收敛轮应 outputSchema=null（方案 A 短路，不注入判别式 JSON）');
    // 收敛轮 setTools([]) 清空工具（bufferText=false -> SSE 逐 chunk 流式）
    expect(runtime.toolSets.last, isEmpty,
        reason: '云端收敛轮应清空 tools（bufferText=false，实现打字机）');
  });

  // 方案 A 守卫：本地 runtime 收敛轮仍走判别式（Phase C 不被方案 A 破坏）。
  test('ReAct 本地收敛轮：hasToolResult 时仍走判别式（Phase C 不被方案 A 破坏）',
      () async {
    final repo = _FakeRepo()..tools = [_descriptor()];
    final registry = NebulaServiceRegistry(repo);
    final provider = NebulaToolProvider(
      registry: registry,
      approval:
          ApprovalManager(dialogHandler: (_) async => const ApprovalApproved()),
      repo: repo,
    );
    final runtime = _SchemaRecordingRuntime([
      Stream<String>.fromIterable(
          ['{"type":"action","tool":"web_search","arguments":{"query":"AI"}}']),
      Stream<String>.fromIterable(
          ['{"type":"finish","text":"搜索到：AI 新闻"}']),
    ]);

    final service = AssistantService(
      contextBuilder: _ctxBuilder(),
      retriever: _retriever(),
      memoryStore: _memory(),
      toolProvider: provider,
      toolAdapter: const LocalToolAdapter(),
      serviceRegistry: registry,
      toolSelector: _AllSelector(),
      llmRuntime: runtime,
    );

    await service.processMessage('搜索AI');

    // 本地 runtime（isLocal=true）：方案 A 不触发，收敛轮仍走判别式（Phase C）。
    expect(runtime.schemas[0], isNotNull, reason: 'action 轮应带判别式 schema');
    expect(runtime.schemas[1], isNotNull,
        reason: '本地收敛轮仍应带判别式 schema（Phase C GBNF 防垃圾，方案 A 不触发）');
  });

  // 方案 A 安全网：云端收敛轮首块以 `{` 开头（模型异常输出 JSON）→ 不流式透传，
  // 走判别式安全网，避免 action JSON 泄漏到 UI（打字机短路被前缀判别拦截）。
  test('ReAct 云端收敛轮：首块以 { 开头走判别式安全网（方案 A 前缀判别）', () async {
    // Synthesizer：最终走判别式收敛，工具结果与收敛文本呼应（grounding 通过）。
    final repo = _FakeRepo()
      ..tools = [_descriptor()]
      ..resultJson = '{"formatted":"搜索到：AI 新闻"}';
    final registry = NebulaServiceRegistry(repo);
    final provider = NebulaToolProvider(
      registry: registry,
      approval:
          ApprovalManager(dialogHandler: (_) async => const ApprovalApproved()),
      repo: repo,
    );
    final adapter = _FakeAdapter([
      const ToolCall(name: 'web_search', arguments: {'query': 'AI'}),
    ]);
    // 轮0：action 调用工具；轮1：收敛轮首块是 `{`（模型异常输出 JSON 倾向），
    // 应被前缀判别拦截 → 追加自然语言引导 continue → 轮2 正常纯文本收敛。
    final runtime = _CloudSchemaRuntime([
      Stream<String>.fromIterable(
          ['{"type":"action","tool":"web_search","arguments":{"query":"AI"}}']),
      Stream<String>.fromIterable([
        '{', // 首块 `{`：前缀判别应拦截（不流式透传）
        '该回复 JSON 开头，应转判别式安全网重试',
      ]),
      Stream<String>.fromIterable(['搜索到：AI 新闻']),
    ]);

    final service = AssistantService(
      contextBuilder: _ctxBuilder(),
      retriever: _retriever(),
      memoryStore: _memory(),
      toolProvider: provider,
      toolAdapter: adapter,
      serviceRegistry: registry,
      toolSelector: _AllSelector(),
      llmRuntime: runtime,
    );

    final result = await service.processMessage('搜索AI');

    // 首块 `{` 被拦截（不 yield JSON 头），走判别式安全网后重新纯文本收敛。
    expect(result, contains('AI 新闻'),
        reason: '首块 { 的 JSON 倾向应走判别式安全网重试，最终纯文本收敛');
    expect(runtime.generateCount, 3,
        reason: '应生成 3 轮（action + JSON 倾向拦截重试 + 纯文本收敛）');
  });

  // 方案 A 零输出守卫（2026-08-24 修复）：云端收敛轮模型输出空流
  // （`Stream.empty()` / 全空白）时，修复前 line 598 的 while 会耗尽整个流、
  // `first` 保持 null → 纯文本路径零 yield → `processMessageStream` 返回空 →
  // UI 气泡空。修复后 `first == null` 与 `{` 开头一样 fall through 判别式
  // 安全网重生成（outputSchema 约束保证有输出），不再静默空气泡。
  test('ReAct 云端收敛轮：模型零输出走判别式重生成（不静默空气泡）', () async {
    // Synthesizer：最终走判别式收敛，工具结果与收敛文本呼应（grounding 通过）。
    final repo = _FakeRepo()
      ..tools = [_descriptor()]
      ..resultJson = '{"formatted":"搜索到：Nebula 是气体尘埃云"}';
    final registry = NebulaServiceRegistry(repo);
    final provider = NebulaToolProvider(
      registry: registry,
      approval:
          ApprovalManager(dialogHandler: (_) async => const ApprovalApproved()),
      repo: repo,
    );
    final adapter = _FakeAdapter([
      const ToolCall(name: 'web_search', arguments: {'query': 'Nebula'}),
    ]);
    // 轮0：action 调用工具；轮1：收敛轮空流（模型零输出 → 触发 fall through）；
    // 轮2：判别式重生成后正常纯文本收敛。
    final runtime = _CloudSchemaRuntime([
      Stream<String>.fromIterable(
          ['{"type":"action","tool":"web_search","arguments":{"query":"Nebula"}}']),
      const Stream<String>.empty(), // 模型零输出
      Stream<String>.fromIterable(['Nebula 是宇宙中的气体尘埃云。']),
    ]);

    final service = AssistantService(
      contextBuilder: _ctxBuilder(),
      retriever: _retriever(),
      memoryStore: _memory(),
      toolProvider: provider,
      toolAdapter: adapter,
      serviceRegistry: registry,
      toolSelector: _AllSelector(),
      llmRuntime: runtime,
    );

    final result = await service.processMessage('搜索Nebula');

    // 零输出轮被 fall through 到判别式重生成，最终收敛产出非空（而非空气泡）。
    expect(result, contains('Nebula'),
        reason: '模型零输出不应静默 return 空，应走判别式重生成产出有效文本');
    expect(result, isNotEmpty, reason: '结果不能为空字符串（空气泡）');
    expect(runtime.generateCount, 3,
        reason: '应生成 3 轮（action + 零输出 fall through + 判别式收敛）');
  });

  // UAT 02-1/02-2 BLOCKER-02 回归：web_search 的 outputSchema 含 array（items）
  // 会被 schemaUnsupported 标记，但 GBNF 约束工具调用轮只用 inputSchema
  // （arguments 字段）。修复前 _buildToolCallSchema 用合并的 schemaUnsupported
  // 把 web_search 排除 → 首轮 outputSchema=null（grammar=false）→ 弱模型失控
  // 输出 `query: Nebula 是什么？` 垃圾。修复后用 inputSchemaUnsupported 过滤，
  // web_search（inputSchema 干净）应能进入 GBNF（首轮 outputSchema 非 null）。
  test('ReAct BLOCKER-02：outputSchema 含 array 的服务仍获得工具调用 GBNF 约束',
      () async {
    // web_search 真实 outputSchema 含 items array；inputSchema 干净（query 必填）。
    final searchWithArrayOutput = Tool(
      name: 'web_search',
      title: '网页搜索',
      description: '搜索互联网',
      category: 'search',
      inputSchema:
          '{"type":"object","properties":{"query":{"type":"string"}},"required":["query"]}',
      outputSchema:
          '{"type":"object","properties":{"formatted":{"type":"string"},'
          '"items":{"type":"array","items":{"type":"object","properties":'
          '{"title":{"type":"string"},"snippet":{"type":"string"},"url":{"type":"string"}}}}}}',
      riskLevel: RiskLevel.LOW,
      version: '1.0.0',
      requiresUserConsent: false,
    );
    // Synthesizer：工具结果与收敛文本呼应（grounding 通过）。
    final repo = _FakeRepo()
      ..tools = [searchWithArrayOutput]
      ..resultJson = '{"formatted":"Nebula 是宇宙中的气体尘埃云。"}';
    final registry = NebulaServiceRegistry(repo);
    final provider = NebulaToolProvider(
      registry: registry,
      approval: ApprovalManager(dialogHandler: (_) async => const ApprovalApproved()),
      repo: repo,
    );
    final adapter = _FakeAdapter([
      const ToolCall(name: 'web_search', arguments: {'query': 'Nebula'}),
    ]);
    final runtime = _SchemaRecordingRuntime([
      // 轮0：工具调用 → 应带 GBNF（outputSchema 非 null）
      Stream<String>.fromIterable(
          ['{"tool":"web_search","arguments":{"query":"Nebula"}}']),
      // 轮1：正常文本收敛
      Stream<String>.fromIterable(['Nebula 是宇宙中的气体尘埃云。']),
    ]);

    final service = AssistantService(
      contextBuilder: _ctxBuilder(),
      retriever: _retriever(),
      memoryStore: _memory(),
      toolProvider: provider,
      toolAdapter: adapter,
      serviceRegistry: registry,
      toolSelector: _AllSelector(),
      llmRuntime: runtime,
    );

    final result = await service.processMessage('搜索Nebula');
    expect(result, 'Nebula 是宇宙中的气体尘埃云。');
    // 关键断言：outputSchema 含 array 的服务，首轮仍须注入工具调用 GBNF。
    expect(runtime.schemas.first, isNotNull,
        reason: 'BLOCKER-02：outputSchema 含 array 不应排除 web_search 的 GBNF 约束');
    expect(repo.callServiceCount, greaterThan(0), reason: 'web_search 应被调用');
  });

  // 方案 A（通用 prompt 引导）：注入工具清单的 system 消息须含通用引导规则，
  // 引导模型缺参时考虑其它工具（如 geo_ip）或本地上下文，而非特判某服务。
  test('ReAct 方案A：system 消息注入通用补参引导（不特判服务）', () async {
    final repo = _FakeRepo()..tools = [_descriptor()];
    final registry = NebulaServiceRegistry(repo);
    final provider = NebulaToolProvider(
      registry: registry,
      approval: ApprovalManager(dialogHandler: (_) async => const ApprovalApproved()),
      repo: repo,
    );
    final adapter = _FakeAdapter([
      const ToolCall(name: 'web_search', arguments: {'query': 'AI'}),
    ]);
    final runtime = _MessageRecordingRuntime([
      Stream<String>.fromIterable(['{"tool":"svc_web_search","arguments":{"query":"AI"}}']),
      Stream<String>.fromIterable(['结果']),
    ]);

    final service = AssistantService(
      contextBuilder: _ctxBuilder(),
      retriever: _retriever(),
      memoryStore: _memory(),
      toolProvider: provider,
      toolAdapter: adapter,
      serviceRegistry: registry,
      toolSelector: _AllSelector(),
      llmRuntime: runtime,
    );

    await service.processMessage('查询');
    final systemMsg = runtime.messageLogs.first
        .where((m) => m.role == 'system')
        .map((m) => m.content)
        .join();
    expect(systemMsg, contains('工具使用引导'),
        reason: 'system 消息应注入通用工具使用引导');
    expect(systemMsg, contains('geo_ip'),
        reason: '引导应提示可考虑其它工具（如 geo_ip 提供用户城市）');
    expect(systemMsg, contains('不要编造'),
        reason: '引导应要求缺参时不编造');
  });

  // 方案 B 多问题分解引导（2026-08-11）：system 消息应含「多问题逐轮分解」
  // 引导，治弱模型在单 action 槽位时把「搜AI新闻+查天气」合并成一个工具调用
  // （Phase D 真机验证发现合并意图）。本地弱模型与云端强模型共用同一引导。
  test('ReAct 方案B：system 消息注入多问题逐轮分解引导', () async {
    final repo = _FakeRepo()..tools = [_descriptor()];
    final registry = NebulaServiceRegistry(repo);
    final provider = NebulaToolProvider(
      registry: registry,
      approval: ApprovalManager(dialogHandler: (_) async => const ApprovalApproved()),
      repo: repo,
    );
    final adapter = _FakeAdapter([
      const ToolCall(name: 'web_search', arguments: {'query': 'AI'}),
    ]);
    final runtime = _MessageRecordingRuntime([
      Stream<String>.fromIterable(['{"tool":"svc_web_search","arguments":{"query":"AI"}}']),
      Stream<String>.fromIterable(['结果']),
    ]);

    final service = AssistantService(
      contextBuilder: _ctxBuilder(),
      retriever: _retriever(),
      memoryStore: _memory(),
      toolProvider: provider,
      toolAdapter: adapter,
      serviceRegistry: registry,
      toolSelector: _AllSelector(),
      llmRuntime: runtime,
    );

    await service.processMessage('查询');
    final systemMsg = runtime.messageLogs.first
        .where((m) => m.role == 'system')
        .map((m) => m.content)
        .join();
    expect(systemMsg, contains('多个独立问题'),
        reason: '引导应提及用户请求可能含多个独立问题');
    expect(systemMsg, contains('逐步处理'),
        reason: '引导应要求多问题逐轮逐步处理');
    expect(systemMsg, contains('每轮'),
        reason: '引导应说明每轮只处理一个子问题');
    expect(systemMsg, contains('不要在一个工具调用里合并多个问题'),
        reason: '引导应明确禁止合并多问题到单个工具调用');
    expect(systemMsg, contains('finish 综合回答'),
        reason: '引导应说明全部完成后再用 finish 综合回答');
  });

  // 方案 B 多工具并发执行（2026-08-11）：一轮解析出多个 ToolCall 时，用
  // Future.wait 并发执行（工具间无依赖时并行加速），单 call 失败隔离不中断
  // 其它工具。验证多个工具都被执行（callServiceCount 累加）。
  test('ReAct 方案B：一轮多工具调用被并发执行（多个都触发）', () async {
    // Synthesizer：工具结果与收敛文本呼应（grounding 通过）。
    final repo = _FakeRepo()
      ..tools = [_descriptor(), _descriptor(id: 'weather')]
      ..resultJson = '{"formatted":"AI 新闻 北京天气"}';
    final registry = NebulaServiceRegistry(repo);
    final provider = NebulaToolProvider(
      registry: registry,
      approval: ApprovalManager(dialogHandler: (_) async => const ApprovalApproved()),
      repo: repo,
    );
    // 首轮解析出两个工具调用（web_search + weather）。
    final adapter = _FakeAdapter([
      const ToolCall(name: 'web_search', arguments: {'query': 'AI'}),
      const ToolCall(name: 'weather', arguments: {'city': '北京'}),
    ]);
    final runtime = _FakeRuntime([
      Stream<String>.fromIterable([
        '{"tool":"svc_web_search","arguments":{"query":"AI"}}',
      ]),
      Stream<String>.fromIterable(['综合：AI 新闻 + 北京天气']),
    ]);

    final service = AssistantService(
      contextBuilder: _ctxBuilder(),
      retriever: _retriever(),
      memoryStore: _memory(),
      toolProvider: provider,
      toolAdapter: adapter,
      serviceRegistry: registry,
      toolSelector: _AllSelector(),
      llmRuntime: runtime,
    );

    final result = await service.processMessage('搜AI新闻并查北京天气');
    expect(result, '综合：AI 新闻 + 北京天气',
        reason: '多工具执行后应收敛出综合回答');
    // 两个工具都应被调用（callServiceCount 累加 >= 2，而非只执行一个）。
    expect(repo.callServiceCount, greaterThanOrEqualTo(2),
        reason: '一轮内的多个工具调用应全部被并发执行');
  });

  // 方案 B（通用事后回填引导）：工具**成功**返回但结果是"提示补参"时，回填
  // 通用引导消息（转向其它工具 / 询问用户），而非原样结果——对任意外部服务通用。
  test('ReAct 方案B：工具成功但结果提示补参时回填通用引导', () async {
    final repo = _FakeRepo()
      ..tools = [_descriptor()]
      // weather 缺 city 的服务端提示（经 schema 校验后 output 含"未指定城市"）
      ..resultJson = '{"formatted":"未指定城市，请在请求参数中提供 city（如 北京）"}';
    final registry = NebulaServiceRegistry(repo);
    final provider = NebulaToolProvider(
      registry: registry,
      approval: ApprovalManager(dialogHandler: (_) async => const ApprovalApproved()),
      repo: repo,
    );
    final adapter = _FakeAdapter([
      const ToolCall(name: 'web_search', arguments: <String, dynamic>{}),
    ]);
    final runtime = _MessageRecordingRuntime([
      Stream<String>.fromIterable(['{"tool":"svc_web_search","arguments":{}}']),
      Stream<String>.fromIterable(['结果']),
    ]);

    final service = AssistantService(
      contextBuilder: _ctxBuilder(),
      retriever: _retriever(),
      memoryStore: _memory(),
      toolProvider: provider,
      toolAdapter: adapter,
      serviceRegistry: registry,
      toolSelector: _AllSelector(),
      llmRuntime: runtime,
    );

    await service.processMessage('查询');
    // 第二轮 messages 里应有 assistant 回填的引导消息（非原样 tool result）
    final assistantText = runtime.messageLogs[1]
        .where((m) => m.role == 'assistant')
        .map((m) => m.content)
        .join();
    expect(assistantText, contains('提示需要补充参数'),
        reason: '结果命中补参词时应回填"提示需要补充参数"引导');
    expect(assistantText, contains('geo_ip'),
        reason: '引导应提示考虑其它工具（如 geo_ip）');
    expect(assistantText, contains('不要编造'),
        reason: '引导应要求不编造参数');
  });

  // 方案 B（通用事后回填引导）：工具调用**异常**文案含补参词时，同样回填通用
  // 引导而非错误原文，让模型转向其它工具 / 询问用户。
  test('ReAct 方案B：工具异常含补参词时回填通用引导', () async {
    final repo = _ParamHintFailingRepo()..tools = [_descriptor()];
    final registry = NebulaServiceRegistry(repo);
    final provider = NebulaToolProvider(
      registry: registry,
      approval: ApprovalManager(dialogHandler: (_) async => const ApprovalApproved()),
      repo: repo,
    );
    final adapter = _FakeAdapter([
      const ToolCall(name: 'web_search', arguments: <String, dynamic>{}),
    ]);
    final runtime = _MessageRecordingRuntime([
      Stream<String>.fromIterable(['{"tool":"svc_web_search","arguments":{}}']),
      Stream<String>.fromIterable(['结果']),
    ]);

    final service = AssistantService(
      contextBuilder: _ctxBuilder(),
      retriever: _retriever(),
      memoryStore: _memory(),
      toolProvider: provider,
      toolAdapter: adapter,
      serviceRegistry: registry,
      toolSelector: _AllSelector(),
      llmRuntime: runtime,
    );

    await service.processMessage('查询');
    final assistantText = runtime.messageLogs[1]
        .where((m) => m.role == 'assistant')
        .map((m) => m.content)
        .join();
    expect(assistantText, contains('提示需要补充参数'),
        reason: '异常含补参词时应回填"提示需要补充参数"引导');
    expect(assistantText, contains('geo_ip'),
        reason: '引导应提示考虑其它工具（如 geo_ip）');
    expect(assistantText, contains('不要编造'),
        reason: '引导应要求不编造参数');
  });

  // Synthesizer：local 判别式收敛，收敛文本忠实转述工具结果 → grounding 通过，
  // 正常 yield 原答案（不误拦）。工具结果经 _FakeRepo.resultJson 提供。
  test('Synthesizer：收敛忠实转述工具结果时正常产出', () async {
    final repo = _FakeRepo()
      ..tools = [_descriptor(id: 'weather')]
      ..resultJson = '{"formatted":"北京 28°C 晴"}';
    final registry = NebulaServiceRegistry(repo);
    final provider = NebulaToolProvider(
      registry: registry,
      approval: ApprovalManager(dialogHandler: (_) async => const ApprovalApproved()),
      repo: repo,
    );
    final runtime = _FakeRuntime([
      // 轮0：action 调用天气工具 → 执行成功，累积工具结果 + 回填。
      Stream<String>.fromIterable(
          ['{"type":"action","tool":"weather","arguments":{"city":"北京"}}']),
      // 轮1：finish 收敛，文本忠实转述工具结果。
      Stream<String>.fromIterable(
          ['{"type":"finish","text":"北京今天 28 度，天气晴朗。"}']),
    ]);

    final service = AssistantService(
      contextBuilder: _ctxBuilder(),
      retriever: _retriever(),
      memoryStore: _memory(),
      toolProvider: provider,
      toolAdapter: const LocalToolAdapter(),
      serviceRegistry: registry,
      toolSelector: _AllSelector(),
      llmRuntime: runtime,
    );

    final result = await service.processMessage('北京天气');
    expect(result, '北京今天 28 度，天气晴朗。',
        reason: '忠实转述工具结果时 grounding 通过，应正常 yield 原答案');
  });

  // Synthesizer：local 判别式收敛，收敛文本完全脱离工具结果（编造/漏转述）→
  // grounding 不通过，降级为提示文本，不把可能胡编的答案抛给用户。
  test('Synthesizer：收敛完全脱离工具结果时降级提示', () async {
    final repo = _FakeRepo()
      ..tools = [_descriptor(id: 'weather')]
      ..resultJson = '{"formatted":"北京 28°C 晴"}';
    final registry = NebulaServiceRegistry(repo);
    final provider = NebulaToolProvider(
      registry: registry,
      approval: ApprovalManager(dialogHandler: (_) async => const ApprovalApproved()),
      repo: repo,
    );
    final runtime = _FakeRuntime([
      // 轮0：action 调用天气工具 → 执行成功，累积工具结果 + 回填。
      Stream<String>.fromIterable(
          ['{"type":"action","tool":"weather","arguments":{"city":"北京"}}']),
      // 轮1：finish 收敛，但文本完全脱离工具结果（模型自由发挥/编造）。
      Stream<String>.fromIterable(
          ['{"type":"finish","text":"我不太确定，请明天再问。"}']),
    ]);

    final service = AssistantService(
      contextBuilder: _ctxBuilder(),
      retriever: _retriever(),
      memoryStore: _memory(),
      toolProvider: provider,
      toolAdapter: const LocalToolAdapter(),
      serviceRegistry: registry,
      toolSelector: _AllSelector(),
      llmRuntime: runtime,
    );

    final result = await service.processMessage('北京天气');
    expect(result, contains('未完整基于工具'),
        reason: '收敛脱离工具结果时 grounding 不通过，应降级为提示文本而非原答案');
  });
}

/// Fake LlmRuntime：记录每次 generate 传入的 [outputSchema]，用于断言 ReAct
/// 工具结果回填后是否释放 GBNF 约束（2026-08-10 收敛 bug 回归测试）。
class _SchemaRecordingRuntime implements LlmRuntime {
  final List<Stream<String>> responses;
  final List<SchemaNode?> schemas = [];
  int generateCount = 0;
  _SchemaRecordingRuntime(this.responses);

  @override
  bool get isLocal => true;

  @override
  void setTools(List<Map<String, dynamic>> tools) {
    // 本地弱模型 no-op：忽略 tools 走 GBNF（Phase 10 原生 fc 仅云端生效）。
  }

  @override
  Stream<String> generate({
    required List<ChatMessage> messages,
    SchemaNode? outputSchema,
    int maxTokens = 256,
    double temp = 0.3,
    double penalty = 1.2,
  }) {
    schemas.add(outputSchema);
    final idx = generateCount < responses.length ? generateCount : responses.length - 1;
    generateCount++;
    return responses[idx];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Fake LlmRuntime：云端模式（isLocal=false），记录 outputSchema 与 setTools 调用，
/// 用于验证方案 A 云端收敛轮打字机：收敛轮不传 schema、tools 被清空、逐 chunk 透传。
class _CloudSchemaRuntime implements LlmRuntime {
  final List<Stream<String>> responses;
  final List<SchemaNode?> schemas = [];
  final List<List<Map<String, dynamic>>> toolSets = [];
  final List<int> maxTokensLog = [];
  int generateCount = 0;
  _CloudSchemaRuntime(this.responses);

  @override
  bool get isLocal => false;

  @override
  void setTools(List<Map<String, dynamic>> tools) {
    toolSets.add(List<Map<String, dynamic>>.from(tools));
  }

  @override
  Stream<String> generate({
    required List<ChatMessage> messages,
    SchemaNode? outputSchema,
    int maxTokens = 256,
    double temp = 0.3,
    double penalty = 1.2,
  }) {
    schemas.add(outputSchema);
    maxTokensLog.add(maxTokens);
    final idx = generateCount < responses.length ? generateCount : responses.length - 1;
    generateCount++;
    return responses[idx];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Fake LlmRuntime：记录每轮 generate 收到的完整 [messages]，供断言 ReAct
/// system 引导（方案 A）与补参回填引导（方案 B）。
class _MessageRecordingRuntime implements LlmRuntime {
  final List<Stream<String>> responses;
  final List<List<ChatMessage>> messageLogs = [];
  int generateCount = 0;
  _MessageRecordingRuntime(this.responses);

  @override
  bool get isLocal => true;

  @override
  void setTools(List<Map<String, dynamic>> tools) {
    // 本地弱模型 no-op：忽略 tools 走 GBNF（Phase 10 原生 fc 仅云端生效）。
  }

  @override
  Stream<String> generate({
    required List<ChatMessage> messages,
    SchemaNode? outputSchema,
    int maxTokens = 256,
    double temp = 0.3,
    double penalty = 1.2,
  }) {
    messageLogs.add(List<ChatMessage>.from(messages));
    final idx = generateCount < responses.length ? generateCount : responses.length - 1;
    generateCount++;
    return responses[idx];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// 记录 trace 事件的 tracer（AI-SPEC §7 可观测性测试）。
class _RecordingTracer implements AgentTracer {
  final events = <String, Map<String, dynamic>>{};
  @override
  void trace(String event, {Map<String, dynamic>? data}) {
    events[event] = data ?? const {};
  }
}

/// 永不收敛的 adapter：每轮都返回 tool call。
class _NonConvergingAdapter extends LLMToolAdapter {
  @override
  List<Map<String, dynamic>> toProviderTools(List<NebulaService> services) => const [];

  @override
  Future<List<ToolCall>> parseToolCalls(
    Stream<String> response, {
    required SchemaNode outputSchema,
  }) async {
    await response.forEach((_) {});
    return const [ToolCall(name: 'web_search', arguments: {})];
  }

  @override
  ToolResultMessage formatToolResult(ToolCall call, ToolResult result) =>
      ToolResultMessage(toolName: call.name, output: result.output);
}

/// callTool 抛错的 Fake repo。
class _FailingRepo extends ExternalQueryRepository {
  _FailingRepo() : super(_NoopCodec());
  List<Tool> tools = [];

  @override
  Future<ListToolsResult> listTools({
    String? category,
    bool onlyAvailable = false,
    List<String>? names,
    String? searchKeyword,
  }) async => ListToolsResult(
    tools: tools,
    cacheTtlSeconds: fixnum.Int64(300),
    versionHash: 'v1',
  );

  @override
  Future<CallToolResult> callTool(String name, String arguments) async {
    throw const NetworkException('服务不可用', code: 1601);
  }
}

/// callTool 抛"缺少必填参数"异常的 Fake repo（方案 B 异常补参引导测试）。
class _ParamHintFailingRepo extends ExternalQueryRepository {
  _ParamHintFailingRepo() : super(_NoopCodec());
  List<Tool> tools = [];

  @override
  Future<ListToolsResult> listTools({
    String? category,
    bool onlyAvailable = false,
    List<String>? names,
    String? searchKeyword,
  }) async => ListToolsResult(
    tools: tools,
    cacheTtlSeconds: fixnum.Int64(300),
    versionHash: 'v1',
  );

  @override
  Future<CallToolResult> callTool(String name, String arguments) async {
    throw const NetworkException('缺少必填参数 city', code: 4009);
  }
}

// ---- 最小依赖 Fake（processMessage 不触碰这些依赖，仅需构造注入） ----
class _CtxBuilder implements LlmContextBuilder {
  /// 真实实现 systemPrompt 组装，供 persona 桥接测试断言注入内容。
  ///
  /// CR-05（2026-09-01）：对齐生产 [LlmContextBuilder.buildSystemPrompt] 的
  /// 「persona 原文在前 + 后缀」顺序——泄漏检测基准是实际注入文本，锚点须与
  /// 复述内容一致（旧 fake 前置「【人设】」会双标题错位，CR-05 后锚点不匹配）。
  @override
  String buildSystemPrompt(CharacterRole character) =>
      '${character.systemPrompt}\n\n【边界】能力声明';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
class _Retriever implements RagRetriever {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
class _Memory implements InSessionMemoryStore {
  _Memory({this.history = const []});

  /// ReAct processMessageStream 现在会读 [InSessionMemoryStore.recent] 注入历史。
  /// 默认空历史（无历史 → 仅发当前 userQuery，行为与原一致）；测试可注入历史
  /// 验证上下文注入。
  final List<AssistantSessionMessage> history;

  @override
  List<AssistantSessionMessage> get recent => List.of(history);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

LlmContextBuilder _ctxBuilder() => _CtxBuilder();
RagRetriever _retriever() => _Retriever();
InSessionMemoryStore _memory() => _Memory();
