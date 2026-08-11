// ignore_for_file: prefer_initializing_formals - 私有字段（_repo/_inputSchema/
// _outputSchema）不能用 `this._x` 作命名参数，须经 initializer 列表赋值（合理用法）。

/// NebulaService：动态发现的外部服务 Skill 模型（Phase 10，FC-01）。
///
/// 将后端 [Tool]（来自 `external/tools/list` RPC，MCP 对齐）映射为客户端可调用
/// 的 [Skill] 实例，实现「后端新增服务客户端零发版」——服务描述运行时动态生成，
/// **不硬编码**服务定义（AC8）。
///
/// 设计要点：
/// - `implements Skill` 以复用 [ApprovalManager] / Planner 三层（R1）。
/// - `id == 'svc_$serviceId'` 命名空间铁律（T-10-02）：与固定 Skill（无前缀）
///   区分，审批 per-skill trust key 亦用此前缀。
/// - [inputSchema] / [outputSchema] 由 [parseJsonSchema] 从服务端 JSON Schema
///   字符串解析；含不支持特性（array/ref/oneOf）回落非结构化并暴露
///   `schemaUnsupported`（RESEARCH Pitfall 4）。
/// - `execute` 走 **strict** [ExternalQueryRepository.callTool]（不 try-catch，
///   错误传播铁律），成功后 `jsonDecode(resultJson)` 为 [SkillSuccess]。
///
/// **MCP 对齐（2026-08-11）**：后端已从 `ServiceDescriptor`（`ListServices` RPC）
/// 迁移到 `Tool`（`external/tools/list` + `external/tools/call`）。本类由
/// [NebulaService.fromTool] 从 [Tool] 构造。
///
/// 本文件为纯 Dart，**不 import package:flutter**。
library;

import 'dart:convert';

import 'package:nebula_flutter/core/error/app_exceptions.dart';
import 'package:nebula_flutter/core/services/llm/core/skill.dart';
import 'package:nebula_flutter/core/services/llm/external/external_query_repository.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/json_schema_parser.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';
import 'package:nebula_flutter/generated/nebula/external/external_service.pb.dart';

/// 动态外部服务 Skill。
///
/// 一个实例对应后端一个 `svc_*` 服务（经 [NebulaService.fromTool] 从
/// [Tool] 构造）。风险等级、输入/输出 schema 均来自服务端描述，
/// 客户端不硬编码。
class NebulaService extends Skill {
  final ExternalQueryRepository _repo;

  /// 原始工具名（如 `'web_search'`），不含 `svc_` 前缀。
  final String serviceId;

  @override
  final String name;

  @override
  final String version;

  @override
  final String description;

  /// 工具分类（如 `'search'` / `'weather'`）。
  final String category;

  /// 是否强制用户确认（服务端声明，与风险等级正交）。
  final bool requiresUserConsent;

  @override
  final SkillRiskLevel riskLevel;

  /// 输入 schema（由服务端 `input_schema_json` 解析）。
  final SchemaSchema _inputSchema;

  /// 输出 schema（由服务端 `output_schema_json` 解析）。
  final SchemaSchema _outputSchema;

  /// 输入/输出 schema 是否含本客户端不支持的特性（已回落非结构化）。
  final bool schemaUnsupported;

  /// 仅输入 schema 是否含本客户端不支持的特性（array/ref/oneOf 等）。
  ///
  /// 与 [schemaUnsupported] 的差异：后者混入 outputSchema 的 unsupported 判定。
  /// GBNF 约束工具调用轮只用 **inputSchema**（`arguments` 字段），因此输出
  /// schema 含 array（如 web_search 的 `items`）不应排除该服务进入工具调用
  /// GBNF —— 否则像 web_search 这类「outputSchema 含 array 但 inputSchema 干净」
  /// 的服务会全程失去 GBNF 约束，弱模型自由输出产生垃圾（BLOCKER-02）。
  final bool inputSchemaUnsupported;

  /// Skill 唯一 id（命名空间铁律：`svc_` 前缀）。
  @override
  String get id => skillId;

  /// `svc_<serviceId>` 形式（Approval trust key / registry 查服务用）。
  String get skillId => 'svc_$serviceId';

  @override
  SchemaSchema get inputSchema => _inputSchema;

  @override
  SchemaSchema get outputSchema => _outputSchema;

  /// 是否需要人工审批：中/高风险 或 requiresUserConsent（追加强制）。
  @override
  bool get requiresApproval =>
      riskLevel != SkillRiskLevel.low || requiresUserConsent;

  /// 构造器（注入 [ExternalQueryRepository] 保持可测性）。
  NebulaService({
    required ExternalQueryRepository repo,
    required this.serviceId,
    required this.name,
    required this.version,
    required this.description,
    required this.category,
    required this.requiresUserConsent,
    required this.riskLevel,
    required SchemaSchema inputSchema,
    required SchemaSchema outputSchema,
    this.schemaUnsupported = false,
    this.inputSchemaUnsupported = false,
  }) : _repo = repo,
       _inputSchema = inputSchema,
       _outputSchema = outputSchema;

  /// 从 [Tool] 构造（MCP 对齐字段映射 + RiskLevel 枚举 switch）。
  ///
  /// MCP 对齐（2026-08-11）：后端 `Tool.name` 对应旧 `ServiceDescriptor.id`
  /// （工具唯一名，如 `'web_search'`），`Tool.title` 对应旧 `name`（显示名）。
  factory NebulaService.fromTool(
    Tool t,
    ExternalQueryRepository repo,
  ) {
    final input = parseJsonSchema(t.inputSchema);
    final output = parseJsonSchema(t.outputSchema);
    return NebulaService(
      repo: repo,
      serviceId: t.name,
      name: t.title,
      version: t.version,
      description: t.description,
      category: t.category,
      requiresUserConsent: t.requiresUserConsent,
      riskLevel: _mapRisk(t.riskLevel),
      inputSchema: input.node,
      outputSchema: output.node,
      schemaUnsupported: input.unsupported || output.unsupported,
      inputSchemaUnsupported: input.unsupported,
    );
  }

  /// 执行服务调用：strict [ExternalQueryRepository.callTool]（不 try-catch）。
  ///
  /// 把 [SkillInput] 的原始入参（[SkillInput.raw]）JSON 编码后传给服务端；成功
  /// 解析 result_json 为 [SkillSuccess]；失败 [AppException] 原样上抛（单 tool
  /// 失败隔离由上层 ReAct 循环处理，此处不吞异常，符合错误传播铁律）。
  ///
  /// MCP 对齐：服务端返回 [CallToolResult]，is_error 为 true 时按失败处理。
  @override
  Future<SkillResult> execute(SkillInput input, SkillContext ctx) async {
    final paramsJson = jsonEncode(input.raw);
    final result = await _repo.callTool(serviceId, paramsJson);
    if (result.isError) {
      throw ServerException(result.resultJson, code: 1000);
    }
    final resultJson = result.resultJson;
    dynamic decoded;
    try {
      decoded = jsonDecode(resultJson);
    } catch (_) {
      // result_json 非 JSON（异常）→ 作为纯文本回填
      decoded = {'raw': resultJson};
    }
    if (decoded is Map) {
      return SkillSuccess(Map<String, dynamic>.from(decoded));
    }
    return SkillSuccess({'result': decoded});
  }

  /// RiskLevel 枚举 → [SkillRiskLevel]（UNKNOWN 保守映射为 medium，A3）。
  static SkillRiskLevel _mapRisk(RiskLevel r) {
    switch (r) {
      case RiskLevel.LOW:
        return SkillRiskLevel.low;
      case RiskLevel.MID:
        return SkillRiskLevel.medium;
      case RiskLevel.HIGH:
        return SkillRiskLevel.high;
      case RiskLevel.RISK_LEVEL_UNKNOWN:
        return SkillRiskLevel.medium; // A3 保守：未知 → 需审批
      default:
        return SkillRiskLevel.medium;
    }
  }
}
