/// 从 Skill metadata dump 生成 SKILL.md（Phase 5 / OBS-04）。
///
/// 用法：
///   dart run tools/generate_skill_docs.dart --json skills_dump.json [--out <dir>] [--skill <name>]
///
/// dump 由运行时 `SkillRegistry().describeAllAsJson()` 产出（{'skills': [...]}），
/// 本脚本对每个 skill 调 [renderSkillDoc] 渲染并写至 `<out>/<name>/SKILL.md`。
///
/// 纯 Dart，**不牵入 Flutter 依赖**，故可直接 `dart run`。
library;

import 'dart:convert';
import 'dart:io';

import 'package:nebula_flutter/core/services/llm/core/skill_doc_template.dart';

void main(List<String> args) {
  String? jsonPath;
  String outDir = '.codebuddy/skills';
  String? onlySkill;

  for (var i = 0; i < args.length; i++) {
    switch (args[i]) {
      case '--json':
        jsonPath = args[++i];
      case '--out':
        outDir = args[++i];
      case '--skill':
        onlySkill = args[++i];
    }
  }

  if (jsonPath == null) {
    stderr.writeln(
      '用法: dart run tools/generate_skill_docs.dart --json <dump.json> [--out <dir>] [--skill <name>]',
    );
    exit(1);
  }

  final file = File(jsonPath);
  if (!file.existsSync()) {
    stderr.writeln('未找到 dump 文件: $jsonPath');
    exit(1);
  }

  final decoded = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
  final skills = (decoded['skills'] as List?) ?? const <dynamic>[];

  var generated = 0;
  for (final raw in skills) {
    final meta = raw as Map<String, dynamic>;
    final name = meta['name'] as String?;
    if (name == null) continue;
    // CR-02：注册名若含大写或非 snake_case，提示其与意图寻址不一致。
    if (name != name.toLowerCase() || name.contains(RegExp(r'[^a-z0-9_]'))) {
      stderr.writeln(
        '警告: Skill 名 "$name" 非 snake_case 约定；discover/describe 按注册名匹配，'
        '可能与 Agent 调度使用的意图字符串不一致。',
      );
    }
    if (onlySkill != null && name != onlySkill) continue;

    final dir = Directory('$outDir/$name');
    dir.createSync(recursive: true);
    final doc = renderSkillDoc(meta);
    File('${dir.path}/SKILL.md').writeAsStringSync(doc);
    stdout.writeln('生成: ${dir.path}/SKILL.md');
    generated++;
  }

  if (onlySkill != null && generated == 0) {
    // IN-03：指定 --skill 但未匹配任何 dump 条目时告警。
    stderr.writeln('警告: --skill "$onlySkill" 未匹配任何 dump 条目，未生成任何 SKILL.md。');
  }
  stdout.writeln('完成：共生成 $generated 个 SKILL.md（输出目录 $outDir）');
}
