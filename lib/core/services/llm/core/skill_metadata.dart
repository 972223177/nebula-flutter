/// Skill 富元数据（Phase 5 / OBS-04）。
///
/// 供 AI 消费与 SKILL.md 生成：从 [Skill] 抽取结构化字段并序列化为 JSON。
/// [SkillCostEstimate] 的 `toJson` / `fromJson` 在本文件以扩展形式补充
/// （原 [SkillCostEstimate] 未携带序列化方法，见 PLAN §B1 §3）。
library;

import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';
import 'package:nebula_flutter/core/services/llm/core/skill.dart';

/// Skill 富元数据（与 [Skill] 契约一致）。
final class SkillMetadata {
  final String name;
  final String version;
  final String description;
  final bool involvesLLM;
  final SkillRiskLevel riskLevel;
  final SkillCostEstimate costEstimate;
  final SchemaSchema inputSchema;
  final SchemaSchema outputSchema;
  final List<String> dependencies;

  const SkillMetadata({
    required this.name,
    required this.version,
    required this.description,
    required this.involvesLLM,
    required this.riskLevel,
    required this.costEstimate,
    required this.inputSchema,
    required this.outputSchema,
    required this.dependencies,
  });

  /// 从 [Skill] 实例抽取元数据。
  factory SkillMetadata.fromSkill(Skill skill) => SkillMetadata(
    name: skill.name,
    version: skill.version,
    description: skill.description,
    involvesLLM: skill.involvesLLM,
    riskLevel: skill.riskLevel,
    costEstimate: skill.costEstimate,
    inputSchema: skill.inputSchema,
    outputSchema: skill.outputSchema,
    dependencies: skill.dependencies,
  );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'name': name,
    'version': version,
    'description': description,
    'involvesLLM': involvesLLM,
    'riskLevel': riskLevel.name,
    'costEstimate': costEstimate.toJson(),
    'inputSchema': inputSchema.toJsonSchema(),
    'outputSchema': outputSchema.toJsonSchema(),
    'dependencies': List<String>.from(dependencies),
  };

  /// 从 JSON 重建（供 CLI / 测试从运行时 [toJson] dump 还原）。
  factory SkillMetadata.fromJson(Map<String, dynamic> json) => SkillMetadata(
    name: json['name'] as String? ?? '',
    version: json['version'] as String? ?? '',
    description: json['description'] as String? ?? '',
    involvesLLM: json['involvesLLM'] as bool? ?? false,
    riskLevel: _riskFromJson(json['riskLevel']),
    costEstimate: SkillCostEstimateJson.fromJson(
      (json['costEstimate'] as Map<String, dynamic>?) ??
          const <String, dynamic>{},
    ),
    inputSchema: _schemaFromJson(
      (json['inputSchema'] as Map<String, dynamic>?) ??
          const <String, dynamic>{},
    ),
    outputSchema: _schemaFromJson(
      (json['outputSchema'] as Map<String, dynamic>?) ??
          const <String, dynamic>{},
    ),
    dependencies:
        (json['dependencies'] as List?)?.cast<String>() ?? const <String>[],
  );
}

/// [SkillCostEstimate] 序列化补充（本 phase 新增，原类无 `toJson`）。
extension SkillCostEstimateJson on SkillCostEstimate {
  Map<String, dynamic> toJson() => <String, dynamic>{
    'tokens': tokens,
    'durationMs': duration.inMilliseconds,
    'level': level.name,
  };

  /// 从 JSON 重建。
  static SkillCostEstimate fromJson(Map<String, dynamic> json) =>
      SkillCostEstimate(
        tokens: json['tokens'] as int? ?? 0,
        duration: Duration(milliseconds: json['durationMs'] as int? ?? 0),
        level: _costLevelFromJson(json['level']),
      );
}

/// 从 JSON Schema dict（[SchemaNode.toJsonSchema] 输出）还原 [SchemaSchema]。
///
/// 支持 object / enum(string) / string / number / bool 五种基本类型，
/// 与 [SchemaNode.toJsonSchema] 输出对齐。
SchemaSchema _schemaFromJson(Map<String, dynamic> json) {
  final type = json['type'] as String?;
  switch (type) {
    case 'object':
      final props =
          (json['properties'] as Map<String, dynamic>?) ??
          const <String, dynamic>{};
      final required =
          (json['required'] as List?)?.cast<String>() ?? const <String>[];
      return SchemaObject(
        properties: <String, SchemaField>{
          for (final entry in props.entries)
            entry.key: SchemaField(
              _schemaFromJson(entry.value as Map<String, dynamic>),
              description:
                  (entry.value as Map<String, dynamic>)['description']
                      as String?,
            ),
        },
        required: required,
      );
    case 'string':
      final enumValues = json['enum'] as List?;
      if (enumValues != null) {
        return SchemaEnum(List<String>.from(enumValues));
      }
      return const SchemaString();
    case 'number':
      return const SchemaNumber();
    case 'bool':
      return const SchemaBool();
    default:
      return const SchemaString();
  }
}

SkillRiskLevel _riskFromJson(Object? raw) {
  final name = raw as String?;
  if (name == null) return SkillRiskLevel.low;
  return SkillRiskLevel.values.firstWhere(
    (e) => e.name == name,
    orElse: () => SkillRiskLevel.low,
  );
}

SkillCostLevel _costLevelFromJson(Object? raw) {
  final name = raw as String?;
  if (name == null) return SkillCostLevel.trivial;
  return SkillCostLevel.values.firstWhere(
    (e) => e.name == name,
    orElse: () => SkillCostLevel.trivial,
  );
}
