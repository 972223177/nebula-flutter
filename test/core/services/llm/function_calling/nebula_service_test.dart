// NebulaService 单测（Phase 10，FC-01）。
//
// 覆盖：fromProto 字段映射、RiskLevel 枚举映射、JSON Schema→SchemaNode 解析、
// requiresApproval、implements Skill + strict callService execute。
//
// 命令铁律：本项目统一用 `flutter test`（禁止 `dart test`）。
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/error/app_exceptions.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec.dart';
import 'package:nebula_flutter/core/services/llm/core/skill.dart';
import 'package:nebula_flutter/core/services/llm/core/skill_registry.dart';
import 'package:nebula_flutter/core/services/llm/external/external_query_repository.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/nebula_service.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/core/services/llm/runtime/local_llm_resource_manager.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';
import 'package:nebula_flutter/core/services/llm/core/skill_context_deps.dart'
    show AgentTracer, CancellationToken, ToolRuntime;
import 'package:nebula_flutter/generated/nebula/external/external_service.pb.dart';

/// Fake ExternalQueryRepository：override callTool 返回可控 result_json。
class _FakeExternalQueryRepository extends ExternalQueryRepository {
  _FakeExternalQueryRepository({this.resultJson = '{}', this.throwError})
      : super(_NoopCodec());

  String resultJson;
  AppException? throwError;
  final List<(String, String)> calls = [];

  @override
  Future<CallToolResult> callTool(String serviceId, String paramsJson) async {
    calls.add((serviceId, paramsJson));
    final err = throwError;
    if (err != null) throw err;
    return CallToolResult(resultJson: resultJson, isError: false);
  }
}

class _NoopCodec implements GrpcCodec {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

SkillContext _ctx() => SkillContext(
      llm: _NoopLlmRuntime(),
      tools: const ToolRuntime.noop(),
      resources: _NoopResourceManager(),
      skills: InMemorySkillRegistry(),
      tracer: const AgentTracer.noop(),
      cancel: const CancellationToken.noop(),
    );

class _NoopLlmRuntime implements LlmRuntime {
  @override
  void setTools(List<Map<String, dynamic>> tools) {
    // 本地弱模型 no-op：忽略 tools 走 GBNF（Phase 10 原生 fc 仅云端生效）。
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoopResourceManager implements LocalLlmResourceManager {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// 构造一个 web_search 服务的 Tool（MCP 对齐）。
Tool _descriptor({
  String id = 'web_search',
  RiskLevel risk = RiskLevel.LOW,
  String inputSchema = '{"type":"object","properties":{"query":{"type":"string"}},"required":["query"]}',
  String outputSchema = '{"type":"object","properties":{"formatted":{"type":"string"}}}',
  bool requiresUserConsent = false,
  String version = '1.0.0',
}) => Tool(
  name: id,
  title: '网页搜索',
  description: '搜索互联网信息',
  category: 'search',
  inputSchema: inputSchema,
  outputSchema: outputSchema,
  riskLevel: risk,
  version: version,
  requiresUserConsent: requiresUserConsent,
);

void main() {
  group('NebulaService.fromProto', () {
    test('字段映射正确 + id 为 svc_ 前缀（FC-01）', () {
      final repo = _FakeExternalQueryRepository();
      final s = NebulaService.fromTool(_descriptor(), repo);

      expect(s.id, 'svc_web_search', reason: 'id 须为 svc_ 前缀命名空间铁律');
      expect(s.name, '网页搜索');
      expect(s.description, '搜索互联网信息');
      expect(s.category, 'search');
      expect(s.version, '1.0.0');
      expect(s.requiresUserConsent, isFalse);
    });

    test('RiskLevel 枚举映射（FC-01）', () {
      final repo = _FakeExternalQueryRepository();
      expect(
        NebulaService.fromTool(_descriptor(risk: RiskLevel.LOW), repo).riskLevel,
        SkillRiskLevel.low,
      );
      expect(
        NebulaService.fromTool(_descriptor(risk: RiskLevel.MID), repo).riskLevel,
        SkillRiskLevel.medium,
      );
      expect(
        NebulaService.fromTool(_descriptor(risk: RiskLevel.HIGH), repo).riskLevel,
        SkillRiskLevel.high,
      );
      expect(
        NebulaService.fromTool(_descriptor(risk: RiskLevel.RISK_LEVEL_UNKNOWN), repo)
            .riskLevel,
        SkillRiskLevel.medium,
        reason: 'A3 保守：UNKNOWN → medium 需审批',
      );
    });

    test('inputSchema/outputSchema 由 JSON Schema 解析（FC-01）', () {
      final repo = _FakeExternalQueryRepository();
      final s = NebulaService.fromTool(
        _descriptor(inputSchema: '{"type":"object","properties":{"query":{"type":"string"}},"required":["query"]}'),
        repo,
      );
      expect(s.inputSchema, isA<SchemaObject>());
      final obj = s.inputSchema as SchemaObject;
      expect(obj.properties.keys, contains('query'));
      expect(obj.required, contains('query'));
    });

    test('含 array/ref/oneOf 回落非结构化不抛错（FC-01）', () {
      final repo = _FakeExternalQueryRepository();
      final s = NebulaService.fromTool(
        _descriptor(inputSchema: '{"type":"object","properties":{"items":{"type":"array"}}}'),
        repo,
      );
      // 不抛异常，且 schemaUnsupported 标记（array 属不支持特性）
      expect(s.schemaUnsupported, isTrue);
      expect(s.inputSchema, isA<SchemaObject>());
    });

    test('非法/空 JSON Schema 回落空对象不抛错（FC-01）', () {
      final repo = _FakeExternalQueryRepository();
      final s = NebulaService.fromTool(
        _descriptor(inputSchema: 'not-json{{{'),
        repo,
      );
      expect(s.inputSchema, isA<SchemaObject>());
      expect(s.schemaUnsupported, isTrue);
    });

    test('requiresApproval：中/高风险或 requiresUserConsent 为 true（FC-01）', () {
      final repo = _FakeExternalQueryRepository();
      // low + 无 consent → 免审批
      expect(
        NebulaService.fromTool(_descriptor(risk: RiskLevel.LOW), repo).requiresApproval,
        isFalse,
      );
      // medium → 需审批
      expect(
        NebulaService.fromTool(_descriptor(risk: RiskLevel.MID), repo).requiresApproval,
        isTrue,
      );
      // low + requiresUserConsent → 需审批
      expect(
        NebulaService.fromTool(
          _descriptor(risk: RiskLevel.LOW, requiresUserConsent: true),
          repo,
        ).requiresApproval,
        isTrue,
      );
    });
  });

  group('NebulaService.execute', () {
    test('implements Skill + strict callService（FC-01）', () async {
      final repo = _FakeExternalQueryRepository(
        resultJson: jsonEncode({'formatted': '结果', 'items': []}),
      );
      final s = NebulaService.fromTool(_descriptor(), repo);

      final result = await s.execute(const SkillInput({'query': 'flutter'}), _ctx());

      expect(result, isA<SkillSuccess>());
      final value = (result as SkillSuccess).value;
      expect(value['formatted'], '结果');
      // callService 收到正确 serviceId + 入参 JSON
      expect(repo.calls.single.$1, 'web_search');
      expect(jsonDecode(repo.calls.single.$2), {'query': 'flutter'});
    });

    test('AppException strict 透传不吞异常（FC-01）', () async {
      final repo = _FakeExternalQueryRepository(
        throwError: const NetworkException('服务不存在', code: 1003),
      );
      final s = NebulaService.fromTool(_descriptor(), repo);

      await expectLater(
        s.execute(const SkillInput({'query': 'x'}), _ctx()),
        throwsA(isA<AppException>()),
      );
    });
  });
}
