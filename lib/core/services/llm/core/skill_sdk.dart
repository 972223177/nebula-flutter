/// Skill SDK 扩展（Phase 5 / OBS-02 + OBS-04）。
///
/// 在 [SkillRegistry] 已有 `describeAll()`（name/version/description/riskLevel）
/// 基础上，以 extension 叠加富元数据 / 发现 / 全量 JSON 导出能力，不改动
/// [SkillRegistry] 原实现。
library;

import 'skill.dart';
import 'skill_metadata.dart';
import 'skill_registry.dart';

/// [SkillRegistry] 的 SDK 扩展。
extension SkillRegistrySdk on SkillRegistry {
  /// 全部 Skill 的富元数据。
  List<SkillMetadata> describeAllMetadata() =>
      list().map(SkillMetadata.fromSkill).toList(growable: false);

  /// 按名查单个 Skill 元数据（不存在返回 null）。
  SkillMetadata? describe(String name) {
    final skill = get(name);
    return skill == null ? null : SkillMetadata.fromSkill(skill);
  }

  /// 按条件发现 Skill 名集合。
  ///
  /// [involvesLLM] 过滤是否依赖 LLM；[minRisk] 过滤最低风险等级
  /// （返回 riskLevel.index >= [minRisk].index 的 Skill）。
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
        'skills': describeAllMetadata().map((m) => m.toJson()).toList(growable: false),
      };
}
