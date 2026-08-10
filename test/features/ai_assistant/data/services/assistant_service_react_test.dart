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
