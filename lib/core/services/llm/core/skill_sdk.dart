/// Skill SDK 扩展（Phase 5 / OBS-02 + OBS-04）。
///
/// 在 [SkillRegistry] 已有 `describeAll()`（name/version/description/riskLevel）
/// 基础上，以 extension 叠加富元数据 / 发现 / 全量 JSON 导出能力，不改动
/// [SkillRegistry] 原实现。
library;

import 'package:nebula_flutter/core/services/llm/core/skill.dart';
import 'package:nebula_flutter/core/services/llm/core/skill_metadata.dart';
import 'package:nebula_flutter/core/services/llm/core/skill_registry.dart';

/// [SkillRegistry] 的 SDK 扩展。
extension SkillRegistrySdk on SkillRegistry {
  /// 全部 Skill 的富元数据。
  List<SkillMetadata> describeAllMetadata() =>
      list().map(SkillMetadata.fromSkill).toList(growable: false);

  /// 按名查单个 Skill 元数据（不存在返回 null）。
  ///
  /// 注意：匹配的是**注册名（`Skill.name`，可能大写，如 `'SearchHistorySkill'`），
  /// 不是** Agent 调度用的意图字符串（如 `'search_history'`）。两者并非同一命名空间
  /// —— 若需按意图回填，请在调用方维护「意图 → Skill.name」映射。
  SkillMetadata? describe(String name) {
    final skill = get(name);
    return skill == null ? null : SkillMetadata.fromSkill(skill);
  }

  /// 按条件发现 Skill 注册名集合。
  ///
  /// [involvesLLM] 过滤是否依赖 LLM；[minRisk] 过滤最低风险等级
  /// （返回 riskLevel.index >= [minRisk].index 的 Skill）。返回的是**注册名**，
  /// 与 Agent 调度用的意图字符串（通常 snake_case 小写）不同命名空间，详见 [describe]。
  Set<String> discover({bool? involvesLLM, SkillRiskLevel? minRisk}) => list()
      .where((s) {
        if (involvesLLM != null && s.involvesLLM != involvesLLM) return false;
        if (minRisk != null && s.riskLevel.index < minRisk.index) return false;
        return true;
      })
      .map((s) => s.name)
      .toSet();

  /// 全量元数据导出为可被 [renderSkillDoc] 消费的 JSON（含 `skills` 列表）。
  Map<String, dynamic> describeAllAsJson() => <String, dynamic>{
    'skills': describeAllMetadata()
        .map((m) => m.toJson())
        .toList(growable: false),
  };
}
