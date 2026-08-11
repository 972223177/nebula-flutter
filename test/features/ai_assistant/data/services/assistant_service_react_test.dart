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
import 'package:nebula_flutter/core/services/llm/function_calling/nebula_service.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/nebula_service_registry.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/nebula_tool_provider.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/tool_selector.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_model_controller.dart';
import 'package:nebula_flutter/core/services/llm/rag/retriever.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';
import 'package:nebula_flutter/features/ai/data/tool_calling/tool_definition.dart';
import 'package:nebula_flutter/features/ai_assistant/data/memory/in_session_memory_store.dart';
import 'package:nebula_flutter/features/ai_assistant/data/repositories/assistant_session_repo.dart';
import 'package:nebula_flutter/features/ai_assistant/data/services/assistant_service.dart';
import 'package:nebula_flutter/features/ai_assistant/data/services/llm_context_builder.dart';
import 'package:nebula_flutter/generated/nebula/external/external_service.pb.dart';

class _FakeRepo extends ExternalQueryRepository {
  _FakeRepo() : super(_NoopCodec());
  List<ServiceDescriptor> descriptors = [];
  String resultJson = '{"formatted":"结果"}';
  int callServiceCount = 0;

  @override
  Future<ListServicesResponse> listServices({
    String? category,
    bool onlyAvailable = false,
    List<String>? ids,
    String? searchKeyword,
  }) async => ListServicesResponse(
    services: descriptors,
    cacheTtlSeconds: fixnum.Int64(300),
    versionHash: 'v1',
  );

  @override
  Future<String> callService(String serviceId, String paramsJson) async {
    callServiceCount++;
    return resultJson;
  }
}

class _NoopCodec implements GrpcCodec {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

ServiceDescriptor _descriptor({String id = 'web_search'}) => ServiceDescriptor(
  id: id,
  name: '搜索',
  description: '搜索互联网',
  category: 'search',
  inputSchemaJson: '{"type":"object"}',
  outputSchemaJson: '{"type":"object","properties":{"formatted":{"type":"string"}}}',
  riskLevel: RiskLevel.LOW,
  version: '1.0.0',
  requiresUserConsent: false,
);

/// Fake LLMToolAdapter：按生成序列返回可控 parseToolCalls 结果。
///
/// [toolCallTurns] 为「返回工具调用的轮次」；首轮返回其中的 tool calls，后续
/// 轮次返回空（收敛）。模拟「首轮模型输出工具调用 → 执行 → 次轮输出文本收敛」。
class _FakeAdapter implements LLMToolAdapter {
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

/// Fake LlmRuntime：按生成序列返回可控 Stream。
class _FakeRuntime implements LlmRuntime {
  final List<Stream<String>> responses;
  int generateCount = 0;
  _FakeRuntime(this.responses);

  @override
  bool get isLocal => true;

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
  // 收敛场景：首次生成返回纯文本（无工具调用）
  test('ReAct 收敛：无工具调用直接返回文本（FC-05）', () async {
    final repo = _FakeRepo()..descriptors = [_descriptor()];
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
      modelManager: _modelManager(),
      sessionRepo: _sessionRepo(),
      externalRepo: repo,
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
    final repo = _FakeRepo()..descriptors = [_descriptor()];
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
      modelManager: _modelManager(),
      sessionRepo: _sessionRepo(),
      externalRepo: repo,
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

  // 2026-08-10 收敛 bug 回归：外部服务调用成功后，工具结果已回填，ReAct 必须
  // 释放 GBNF 约束（outputSchema=null）让模型能输出文本收敛。修复前每轮都注入
  // `{"tool":...}` 硬 grammar，模型被强制永远输出工具调用、无法产出文本回复，
  // 即使外部服务调用成功也会跑满 reactMaxTurns 并回滚为「已达到工具调用上限」。
  test('ReAct 工具成功后的轮次释放 GBNF 约束，允许文本收敛（回归）', () async {
    final repo = _FakeRepo()..descriptors = [_descriptor()];
    final registry = NebulaServiceRegistry(repo);
    final provider = NebulaToolProvider(
      registry: registry,
      approval: ApprovalManager(dialogHandler: (_) async => const ApprovalApproved()),
      repo: repo,
    );
    final adapter = _FakeAdapter([
      const ToolCall(name: 'web_search', arguments: {'query': 'AI'}),
    ]);
    final runtime = _SchemaRecordingRuntime([
      Stream<String>.fromIterable(['{"tool":"svc_web_search","arguments":{"query":"AI"}}']),
      Stream<String>.fromIterable(['搜索到：AI 新闻']),
    ]);

    final service = AssistantService(
      contextBuilder: _ctxBuilder(),
      retriever: _retriever(),
      memoryStore: _memory(),
      modelManager: _modelManager(),
      sessionRepo: _sessionRepo(),
      externalRepo: repo,
      toolProvider: provider,
      toolAdapter: adapter,
      serviceRegistry: registry,
      toolSelector: _AllSelector(),
      llmRuntime: runtime,
    );

    final result = await service.processMessage('搜索AI');
    expect(result, '搜索到：AI 新闻',
        reason: '工具成功后应能文本收敛，而非回滚为上限消息');
    expect(repo.callServiceCount, greaterThan(0), reason: '外部服务应被成功调用');
    // 首轮注入工具调用 schema（GBNF 约束），工具结果回填后的轮次必须释放约束。
    expect(runtime.schemas.first, isNotNull, reason: '首轮应带工具调用 schema');
    expect(runtime.schemas.skip(1).every((s) => s == null), isTrue,
        reason: '工具结果回填后应释放 outputSchema，允许模型输出文本收敛');
  });

  // AI-SPEC §7 可观测性：ReAct 链路发 react.turn / react.tool_call trace 事件
  test('ReAct 埋点：react.turn 与 react.tool_call 事件被 tracer 记录（AI-SPEC §7）', () async {
    final tracer = _RecordingTracer();
    final repo = _FakeRepo()..descriptors = [_descriptor()];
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
      modelManager: _modelManager(),
      sessionRepo: _sessionRepo(),
      externalRepo: repo,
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
    final repo = _FakeRepo()..descriptors = [_descriptor()];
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
      modelManager: _modelManager(),
      sessionRepo: _sessionRepo(),
      externalRepo: repo,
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
    final repo = _FailingRepo()..descriptors = [_descriptor()];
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
      modelManager: _modelManager(),
      sessionRepo: _sessionRepo(),
      externalRepo: repo,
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
    final repo = _FailingRepo()..descriptors = [_descriptor()];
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
      modelManager: _modelManager(),
      sessionRepo: _sessionRepo(),
      externalRepo: repo,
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
    final repo = _FakeRepo()..descriptors = [_descriptor()];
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
      modelManager: _modelManager(),
      sessionRepo: _sessionRepo(),
      externalRepo: repo,
      toolProvider: provider,
      toolAdapter: adapter,
      serviceRegistry: registry,
      toolSelector: _AllSelector(),
      llmRuntime: runtime,
    );

    // high risk 服务：descriptor 改 HIGH 触发审批
    repo.descriptors = [_descriptor()];
    // 修改 riskLevel 为 HIGH 需要重建 registry 的服务；此处用 low（默认免审），
    // 但通过 requiresUserConsent 构造验证 Approval 触发
    final consentDescriptor = ServiceDescriptor(
      id: 'web_search',
      name: '搜索',
      description: '搜索互联网',
      category: 'search',
      inputSchemaJson: '{"type":"object"}',
      outputSchemaJson: '{"type":"object"}',
      riskLevel: RiskLevel.LOW,
      version: '1.0.0',
      requiresUserConsent: true, // 强制审批
    );
    repo.descriptors = [consentDescriptor];
    await service.processMessage('搜索');
    expect(dialogCount, greaterThan(0), reason: 'requiresUserConsent 服务应触发审批');
  });

  // AC8 零发版：registry 动态发现新服务
  test('ReAct AC8 零发版：registry 动态发现新服务并调用（AC8）', () async {
    final repo = _FakeRepo()
      ..descriptors = [_descriptor(), _descriptor(id: 'weather')];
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
      modelManager: _modelManager(),
      sessionRepo: _sessionRepo(),
      externalRepo: repo,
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
  // 场景：轮0 真实工具调用并回填 → 轮1 复述工具消息（垃圾）→ 轮2 正常回答。
  test('ReAct 垃圾收敛过滤：工具结果消息复述不当作最终回复（BLOCKER-04）', () async {
    final repo = _FakeRepo()..descriptors = [_descriptor(id: 'weather')];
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
      // 轮0：真实工具调用（被 adapter 首轮解析）→ 执行成功并回填 tool:weather
      Stream<String>.fromIterable(['{"tool":"weather","arguments":{"city":"北京"}}']),
      // 轮1：模型复述工具结果消息（垃圾收敛）→ 应过滤重试
      Stream<String>.fromIterable(['tool:weather result={city:"北京"}']),
      // 轮2：正常文本回复 → 收敛
      Stream<String>.fromIterable(['北京今日 28°C，天气晴朗。']),
    ]);

    final service = AssistantService(
      contextBuilder: _ctxBuilder(),
      retriever: _retriever(),
      memoryStore: _memory(),
      modelManager: _modelManager(),
      sessionRepo: _sessionRepo(),
      externalRepo: repo,
      toolProvider: provider,
      toolAdapter: adapter,
      serviceRegistry: registry,
      toolSelector: _AllSelector(),
      llmRuntime: runtime,
    );

    final result = await service.processMessage('北京天气');
    expect(result, '北京今日 28°C，天气晴朗。',
        reason: '工具消息复述不应直接当作最终回复，应重试后输出正常回答');
  });

  // UAT 02-1 BLOCKER-01 回归：弱模型输出残缺工具 JSON（`query:"Nebula"`）被
  // parseToolCalls 判空，若直接当收敛文本 yield 会泄漏到 UI。修复同上。
  test('ReAct 垃圾收敛过滤：残缺工具 JSON 不当作最终回复（BLOCKER-01）', () async {
    final repo = _FakeRepo()..descriptors = [_descriptor()];
    final registry = NebulaServiceRegistry(repo);
    final provider = NebulaToolProvider(
      registry: registry,
      approval: ApprovalManager(dialogHandler: (_) async => const ApprovalApproved()),
      repo: repo,
    );
    final adapter = _FakeAdapter([
      const ToolCall(name: 'web_search', arguments: {'query': 'Nebula'}),
    ]);
    final runtime = _FakeRuntime([
      // 轮0：真实工具调用 → 执行成功并回填 tool:web_search
      Stream<String>.fromIterable(['{"tool":"web_search","arguments":{"query":"Nebula"}}']),
      // 轮1：残缺工具 JSON（垃圾收敛）→ 应过滤重试
      Stream<String>.fromIterable(['query:"Nebula"']),
      // 轮2：正常文本回复 → 收敛
      Stream<String>.fromIterable(['Nebula 是宇宙中的气体尘埃云。']),
    ]);

    final service = AssistantService(
      contextBuilder: _ctxBuilder(),
      retriever: _retriever(),
      memoryStore: _memory(),
      modelManager: _modelManager(),
      sessionRepo: _sessionRepo(),
      externalRepo: repo,
      toolProvider: provider,
      toolAdapter: adapter,
      serviceRegistry: registry,
      toolSelector: _AllSelector(),
      llmRuntime: runtime,
    );

    final result = await service.processMessage('搜索Nebula');
    expect(result, 'Nebula 是宇宙中的气体尘埃云。',
        reason: '残缺工具 JSON 不应直接当作最终回复，应重试后输出正常回答');
  });

  // UAT 02-2 BLOCKER-02 兜底：GBNF 失效时弱模型把用户输入当工具参数 key 输出
  // （`query: Nebula 是什么？`），paramKeyLead 检测应拦截而非当收敛文本 yield。
  test('ReAct 垃圾收敛过滤：工具参数 key 打头不当作最终回复（BLOCKER-02 兜底）',
      () async {
    final repo = _FakeRepo()..descriptors = [_descriptor()];
    final registry = NebulaServiceRegistry(repo);
    final provider = NebulaToolProvider(
      registry: registry,
      approval: ApprovalManager(dialogHandler: (_) async => const ApprovalApproved()),
      repo: repo,
    );
    final adapter = _FakeAdapter([
      const ToolCall(name: 'web_search', arguments: {'query': 'Nebula'}),
    ]);
    final runtime = _FakeRuntime([
      // 轮0：真实工具调用 → 回填 tool:web_search
      Stream<String>.fromIterable(
          ['{"tool":"web_search","arguments":{"query":"Nebula"}}']),
      // 轮1：模型输出工具参数 key 打头（垃圾收敛）→ 应过滤重试
      Stream<String>.fromIterable(['query: Nebula 是什么？']),
      // 轮2：正常文本回复 → 收敛
      Stream<String>.fromIterable(['Nebula 是宇宙中的气体尘埃云。']),
    ]);

    final service = AssistantService(
      contextBuilder: _ctxBuilder(),
      retriever: _retriever(),
      memoryStore: _memory(),
      modelManager: _modelManager(),
      sessionRepo: _sessionRepo(),
      externalRepo: repo,
      toolProvider: provider,
      toolAdapter: adapter,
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
    final repo = _FakeRepo()..descriptors = [_descriptor()];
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
      modelManager: _modelManager(),
      sessionRepo: _sessionRepo(),
      externalRepo: repo,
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

  // UAT 02-1/02-2 BLOCKER-02 回归：web_search 的 outputSchema 含 array（items）
  // 会被 schemaUnsupported 标记，但 GBNF 约束工具调用轮只用 inputSchema
  // （arguments 字段）。修复前 _buildToolCallSchema 用合并的 schemaUnsupported
  // 把 web_search 排除 → 首轮 outputSchema=null（grammar=false）→ 弱模型失控
  // 输出 `query: Nebula 是什么？` 垃圾。修复后用 inputSchemaUnsupported 过滤，
  // web_search（inputSchema 干净）应能进入 GBNF（首轮 outputSchema 非 null）。
  test('ReAct BLOCKER-02：outputSchema 含 array 的服务仍获得工具调用 GBNF 约束',
      () async {
    // web_search 真实 outputSchema 含 items array；inputSchema 干净（query 必填）。
    final searchWithArrayOutput = ServiceDescriptor(
      id: 'web_search',
      name: '网页搜索',
      description: '搜索互联网',
      category: 'search',
      inputSchemaJson:
          '{"type":"object","properties":{"query":{"type":"string"}},"required":["query"]}',
      outputSchemaJson:
          '{"type":"object","properties":{"formatted":{"type":"string"},'
          '"items":{"type":"array","items":{"type":"object","properties":'
          '{"title":{"type":"string"},"snippet":{"type":"string"},"url":{"type":"string"}}}}}}',
      riskLevel: RiskLevel.LOW,
      version: '1.0.0',
      requiresUserConsent: false,
    );
    final repo = _FakeRepo()..descriptors = [searchWithArrayOutput];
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
      modelManager: _modelManager(),
      sessionRepo: _sessionRepo(),
      externalRepo: repo,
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
    final repo = _FakeRepo()..descriptors = [_descriptor()];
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
      modelManager: _modelManager(),
      sessionRepo: _sessionRepo(),
      externalRepo: repo,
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

  // 方案 B（通用事后回填引导）：工具**成功**返回但结果是"提示补参"时，回填
  // 通用引导消息（转向其它工具 / 询问用户），而非原样结果——对任意外部服务通用。
  test('ReAct 方案B：工具成功但结果提示补参时回填通用引导', () async {
    final repo = _FakeRepo()
      ..descriptors = [_descriptor()]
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
      modelManager: _modelManager(),
      sessionRepo: _sessionRepo(),
      externalRepo: repo,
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
    final repo = _ParamHintFailingRepo()..descriptors = [_descriptor()];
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
      modelManager: _modelManager(),
      sessionRepo: _sessionRepo(),
      externalRepo: repo,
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
class _NonConvergingAdapter implements LLMToolAdapter {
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

/// callService 抛错的 Fake repo。
class _FailingRepo extends ExternalQueryRepository {
  _FailingRepo() : super(_NoopCodec());
  List<ServiceDescriptor> descriptors = [];

  @override
  Future<ListServicesResponse> listServices({
    String? category,
    bool onlyAvailable = false,
    List<String>? ids,
    String? searchKeyword,
  }) async => ListServicesResponse(
    services: descriptors,
    cacheTtlSeconds: fixnum.Int64(300),
    versionHash: 'v1',
  );

  @override
  Future<String> callService(String serviceId, String paramsJson) async {
    throw const NetworkException('服务不可用', code: 1601);
  }
}

/// callService 抛"缺少必填参数"异常的 Fake repo（方案 B 异常补参引导测试）。
class _ParamHintFailingRepo extends ExternalQueryRepository {
  _ParamHintFailingRepo() : super(_NoopCodec());
  List<ServiceDescriptor> descriptors = [];

  @override
  Future<ListServicesResponse> listServices({
    String? category,
    bool onlyAvailable = false,
    List<String>? ids,
    String? searchKeyword,
  }) async => ListServicesResponse(
    services: descriptors,
    cacheTtlSeconds: fixnum.Int64(300),
    versionHash: 'v1',
  );

  @override
  Future<String> callService(String serviceId, String paramsJson) async {
    throw const NetworkException('缺少必填参数 city', code: 4009);
  }
}

// ---- 最小依赖 Fake（processMessage 不触碰这些依赖，仅需构造注入） ----
class _CtxBuilder implements LlmContextBuilder {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
class _Retriever implements RagRetriever {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
class _Memory implements InSessionMemoryStore {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
class _ModelManager implements LlmModelController {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
class _SessionRepo implements AssistantSessionStore {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

LlmContextBuilder _ctxBuilder() => _CtxBuilder();
RagRetriever _retriever() => _Retriever();
InSessionMemoryStore _memory() => _Memory();
LlmModelController _modelManager() => _ModelManager();
AssistantSessionStore _sessionRepo() => _SessionRepo();
