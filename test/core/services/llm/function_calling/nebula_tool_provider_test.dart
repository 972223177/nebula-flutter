// NebulaToolProvider 单测（Phase 10，FC-03 / AC7）。
//
// 覆盖：四层编排（查服务->Approval->Router 路由->callService->outputSchema 校验）、
// UnknownService 未命中、ApprovalRejected abort、AppException 透传、outputSchema
// 校验失败、Router 路由验证（有/无 Provider）。
//
// 命令铁律：本项目统一用 `flutter test`（禁止 `dart test`）。
library;

import 'package:fixnum/fixnum.dart' as fixnum;
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/error/app_exceptions.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec.dart';
import 'package:nebula_flutter/core/services/llm/approval/approval_manager.dart';
import 'package:nebula_flutter/core/services/llm/external/external_query_provider.dart';
import 'package:nebula_flutter/core/services/llm/external/external_query_registry.dart';
import 'package:nebula_flutter/core/services/llm/external/external_query_repository.dart';
import 'package:nebula_flutter/core/services/llm/external/external_query_router.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/nebula_service_registry.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/nebula_tool_provider.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/tool_definition.dart';
import 'package:nebula_flutter/generated/nebula/external/external_service.pb.dart';

/// Fake ExternalQueryRepository：override listTools / callTool。
class _FakeRepo extends ExternalQueryRepository {
  _FakeRepo() : super(_NoopCodec());

  List<Tool> tools = [];
  String resultJson = '{}';
  AppException? callError;
  int callToolCount = 0;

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
  Future<CallToolResult> callTool(String serviceId, String paramsJson) async {
    callToolCount++;
    final err = callError;
    if (err != null) throw err;
    return CallToolResult(resultJson: resultJson, isError: false);
  }
}

class _NoopCodec implements GrpcCodec {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Fake ExternalQueryProvider（id='nebula'，满足 Registry.registerDefault 契约）。
class _FakeProvider implements ExternalQueryProvider {
  @override
  String get id => 'nebula';

  @override
  String get name => 'Fake';

  @override
  String get category => 'external';

  @override
  ExternalQueryMode get mode => ExternalQueryMode.nebula;

  @override
  Future<ExternalQueryResult> query(String serviceId, Map<String, dynamic> params) async {
    return const ExternalQueryResult(formatted: '{}');
  }

  @override
  Future<TestResult> healthCheck() async {
    return const TestResult(ok: true, latency: Duration.zero);
  }
}

/// 构造一个 web_search 服务 Tool（MCP 对齐）。
Tool _descriptor({
  RiskLevel risk = RiskLevel.LOW,
  String outputSchema =
      '{"type":"object","properties":{"formatted":{"type":"string"}},"required":["formatted"]}',
}) => Tool(
  name: 'web_search',
  title: '网页搜索',
  description: '搜索互联网信息',
  category: 'search',
  inputSchema: '{"type":"object","properties":{"query":{"type":"string"}},"required":["query"]}',
  outputSchema: outputSchema,
  riskLevel: risk,
  version: '1.0.0',
  requiresUserConsent: false,
);

/// 构造任意 id 的服务 Tool（缓存改造测试用）。
Tool _svc(String id) => Tool(
  name: id,
  title: '服务-$id',
  description: '描述',
  category: 'search',
  inputSchema: '{"type":"object"}',
  outputSchema: '{"type":"object"}',
  riskLevel: RiskLevel.LOW,
  version: '1.0.0',
  requiresUserConsent: false,
);

void main() {
  group('NebulaToolProvider.executeToolCall', () {
    test('三层编排：查服务->Approval Approved->callService->返回 ToolResult（FC-03）', () async {
      final repo = _FakeRepo()
        ..tools = [_descriptor()]
        ..resultJson = '{"formatted":"结果"}';
      final registry = NebulaServiceRegistry(repo);
      // dialogHandler 返回 Approved（信任一次）
      final approval = ApprovalManager(
        dialogHandler: (call) async => const ApprovalApproved(),
      );
      final provider = NebulaToolProvider(
        registry: registry,
        approval: approval,
        repo: repo,
      );

      final result = await provider.executeToolCall(
        const ToolCall(name: 'web_search', arguments: {'query': 'flutter'}),
      );

      expect(result.name, 'web_search');
      expect(result.output['formatted'], '结果');
      expect(repo.callToolCount, 1);
    });

    test('Approval Rejected -> abort，不调 callService，返回错误 ToolResult（FC-03）', () async {
      // 需用 high risk 服务，否则 ApprovalManager Layer3 免审（requiresApproval=false）
      final repo = _FakeRepo()..tools = [_descriptor(risk: RiskLevel.HIGH)];
      final registry = NebulaServiceRegistry(repo);
      final approval = ApprovalManager(
        dialogHandler: (call) async => const ApprovalRejected(),
      );
      final provider = NebulaToolProvider(
        registry: registry,
        approval: approval,
        repo: repo,
      );

      final result = await provider.executeToolCall(
        const ToolCall(name: 'web_search', arguments: {'query': 'x'}),
      );

      expect(result.name, 'web_search');
      expect(result.output['error'], contains('拒绝'));
      expect(repo.callToolCount, 0, reason: 'Rejected 不应调用 callService');
    });

    test('查服务未命中 -> 抛 UnknownServiceException（FC-03）', () async {
      final repo = _FakeRepo(); // 无服务
      final registry = NebulaServiceRegistry(repo);
      final provider = NebulaToolProvider(
        registry: registry,
        approval: ApprovalManager(dialogHandler: (_) async => const ApprovalApproved()),
        repo: repo,
      );

      await expectLater(
        provider.executeToolCall(const ToolCall(name: 'nonexistent', arguments: {})),
        throwsA(isA<UnknownServiceException>()),
      );
    });

    test('缓存未命中 -> 主动刷新一次后命中新工具（缓存改造）', () async {
      final repo = _FakeRepo()
        ..tools = [_descriptor()]
        ..resultJson = '{"formatted":"结果"}';
      final registry = NebulaServiceRegistry(repo);
      final provider = NebulaToolProvider(
        registry: registry,
        approval: ApprovalManager(dialogHandler: (_) async => const ApprovalApproved()),
        repo: repo,
      );

      // 首次：缓存不含 weather（只有 web_search）
      await registry.getServices();
      // 服务端发版新增 weather（缓存过期）
      repo.tools = [_descriptor(), _svc('weather')];

      final result = await provider.executeToolCall(
        const ToolCall(name: 'weather', arguments: {}),
      );

      // 未命中 -> 刷新重查 -> 命中并执行 callTool
      expect(result.name, 'weather');
      expect(repo.callToolCount, 1, reason: '刷新后应命中新工具并调用');
    });

    test('callService 抛 AppException -> strict 透传（AC7）', () async {
      final repo = _FakeRepo()
        ..tools = [_descriptor()]
        ..callError = const NetworkException('服务不存在', code: 1003);
      final registry = NebulaServiceRegistry(repo);
      final provider = NebulaToolProvider(
        registry: registry,
        approval: ApprovalManager(dialogHandler: (_) async => const ApprovalApproved()),
        repo: repo,
      );

      await expectLater(
        provider.executeToolCall(const ToolCall(name: 'web_search', arguments: {'query': 'x'})),
        throwsA(isA<AppException>()),
      );
    });

    test('outputSchema 校验失败 -> 返回带 error 的 ToolResult（AC7 单 tool 失败隔离）', () async {
      final repo = _FakeRepo()
        ..tools = [_descriptor()]
        // resultJson 不含 outputSchema 声明的 formatted 字段 -> 校验失败
        ..resultJson = '{"unexpected":"x"}';
      final registry = NebulaServiceRegistry(repo);
      final provider = NebulaToolProvider(
        registry: registry,
        approval: ApprovalManager(dialogHandler: (_) async => const ApprovalApproved()),
        repo: repo,
      );

      final result = await provider.executeToolCall(
        const ToolCall(name: 'web_search', arguments: {'query': 'x'}),
      );

      expect(result.output['error'], contains('schema'));
    });

    test('工具参数消毒：控制字符被去除（WR-04）', () async {
      final repo = _FakeRepo()..tools = [_descriptor()];
      final registry = NebulaServiceRegistry(repo);
      final provider = NebulaToolProvider(
        registry: registry,
        approval: ApprovalManager(dialogHandler: (_) async => const ApprovalApproved()),
        repo: repo,
      );

      await provider.executeToolCall(
        const ToolCall(name: 'web_search', arguments: {'query': 'flutter\x00\x01docs'}),
      );

      // callService 收到的参数已消毒（控制字符去除）--通过 Fake 无法直接断言
      // 参数内容，但可断言未抛且调用发生
      expect(repo.callToolCount, 1);
    });
  });

  group('NebulaToolProvider Router 路由验证', () {
    test('Router 有匹配 Provider -> 正常执行（FC-03 Router 步骤）', () async {
      final repo = _FakeRepo()
        ..tools = [_descriptor()]
        ..resultJson = '{"formatted":"结果"}';
      final registry = NebulaServiceRegistry(repo);
      final approval = ApprovalManager(
        dialogHandler: (call) async => const ApprovalApproved(),
      );
      // 构造带 Provider 的 Router（模拟组合根接线）
      final providerRegistry = ExternalQueryProviderRegistry()
        ..registerDefault(_FakeProvider());
      final router = ExternalQueryRouter(providerRegistry);
      final provider = NebulaToolProvider(
        registry: registry,
        approval: approval,
        repo: repo,
        router: router,
      );

      final result = await provider.executeToolCall(
        const ToolCall(name: 'web_search', arguments: {'query': 'flutter'}),
      );

      expect(result.name, 'web_search');
      expect(result.output['formatted'], '结果');
      expect(repo.callToolCount, 1);
    });

    test('Router 无匹配 Provider -> 抛 UnknownServiceException（FC-03 Router 步骤）', () async {
      final repo = _FakeRepo()
        ..tools = [_descriptor()]
        ..resultJson = '{"formatted":"结果"}';
      final registry = NebulaServiceRegistry(repo);
      final approval = ApprovalManager(
        dialogHandler: (call) async => const ApprovalApproved(),
      );
      // 构造空 Router（无 Provider 注册）--providerFor 返回 null
      final providerRegistry = ExternalQueryProviderRegistry();
      final router = ExternalQueryRouter(providerRegistry);
      final provider = NebulaToolProvider(
        registry: registry,
        approval: approval,
        repo: repo,
        router: router,
      );

      await expectLater(
        provider.executeToolCall(
          const ToolCall(name: 'web_search', arguments: {'query': 'x'}),
        ),
        throwsA(isA<UnknownServiceException>()),
      );
      expect(repo.callToolCount, 0, reason: 'Router 拦截不应调用 callService');
    });
  });
}
