/// SKILL.md 文档模板渲染（Phase 5 / OBS-04）。
///
/// 纯函数，**不 import 任何 skill 文件**（只接收 [SkillMetadata.toJson] 的
/// `Map<String, dynamic>`），因此可在无 Flutter 依赖的 CLI（`dart run`）与
/// 测试中独立使用。每个 Skill 可经 [renderSkillDoc] 自动生成对应 SKILL.md。
library;

import 'dart:convert';

/// 渲染单条 Skill 元数据为 SKILL.md 文本。
///
/// [metaJson] 为 [SkillMetadata.toJson] 的输出（含 name/version/description/
/// involvesLLM/riskLevel/costEstimate/inputSchema/outputSchema/dependencies）。
///
/// 输出含 YAML frontmatter（name/version/involvesLLM/riskLevel/costEstimate），
/// 供 AI Assistant 自动发现并选择 Skill。
String renderSkillDoc(Map<String, dynamic> metaJson) {
  final name = metaJson['name'] as String? ?? '';
  final version = metaJson['version'] as String? ?? '';
  final description = metaJson['description'] as String? ?? '';
  final involvesLLM = metaJson['involvesLLM'] as bool? ?? false;
  final riskLevel = metaJson['riskLevel'] as String? ?? 'unknown';
  final cost = metaJson['costEstimate'] as Map<String, dynamic>? ?? <String, dynamic>{};
  final inputSchema = metaJson['inputSchema'] as Map<String, dynamic>?;
  final outputSchema = metaJson['outputSchema'] as Map<String, dynamic>?;
  final deps = metaJson['dependencies'] as List? ?? const <dynamic>[];

  final buffer = StringBuffer();
  buffer.writeln('---');
  buffer.writeln('name: $name');
  buffer.writeln('version: $version');
  buffer.writeln('involvesLLM: $involvesLLM');
  buffer.writeln('riskLevel: $riskLevel');
  buffer.writeln('costEstimate: ${const JsonEncoder.withIndent('  ').convert(cost)}');
  buffer.writeln('---');
  buffer.writeln();
  buffer.writeln('# $name');
  buffer.writeln();
  buffer.writeln(description);
  buffer.writeln();
  buffer.writeln('## Risk');
  buffer.writeln();
  buffer.writeln('riskLevel: $riskLevel');
  buffer.writeln();
  buffer.writeln('## Cost');
  buffer.writeln();
  buffer.writeln('tokens: ${cost['tokens']}');
  buffer.writeln('durationMs: ${cost['durationMs']}');
  buffer.writeln('level: ${cost['level']}');
  buffer.writeln();
  if (inputSchema != null) {
    buffer.writeln('## Input Schema');
    buffer.writeln();
    buffer.writeln('```json');
    buffer.writeln(const JsonEncoder.withIndent('  ').convert(inputSchema));
    buffer.writeln('```');
    buffer.writeln();
  }
  if (outputSchema != null) {
    buffer.writeln('## Output Schema');
    buffer.writeln();
    buffer.writeln('```json');
    buffer.writeln(const JsonEncoder.withIndent('  ').convert(outputSchema));
    buffer.writeln('```');
    buffer.writeln();
  }
  if (deps.isNotEmpty) {
    buffer.writeln('## Dependencies');
    buffer.writeln();
    for (final d in deps) {
      buffer.writeln('- $d');
    }
    buffer.writeln();
  }
  return buffer.toString();
}
