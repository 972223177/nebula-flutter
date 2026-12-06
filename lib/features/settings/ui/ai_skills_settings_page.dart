/// AI Skill 信任管理页（APPROVAL-06，Phase 4）。
///
/// 顶部全局模式单选（每次询问推荐 / 完全信任所有），下方按 [skillRegistryProvider]
/// 全量 Skill 展示每 Skill 的信任状态与元信息（描述 / 耗时 / token / 是否调 LLM），
/// 并提供「永久信任」/「取消信任」操作。所有状态来自 [approvalPreferencesProvider]，
/// 变更即时落盘。
///
/// Phase 8: C2 高级直连选项待定，本页不暴露 customDirect。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/services/llm/approval/approval_preferences.dart';
import 'package:nebula_flutter/core/services/llm/approval/approval_preferences_notifier.dart';
import 'package:nebula_flutter/core/services/llm/core/skill.dart';
import 'package:nebula_flutter/core/services/llm/manifest/manifest_skill.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';
import 'package:nebula_flutter/core/theme/section_bg.dart';
import 'package:nebula_flutter/core/theme/theme_profile.dart';
import 'package:nebula_flutter/core/widgets/nebula_app_bar.dart';
import 'package:nebula_flutter/core/widgets/nebula_list_tile.dart';
import 'package:nebula_flutter/core/widgets/nebula_scaffold.dart';
import 'package:nebula_flutter/features/ai/providers/smart_reply_service_provider.dart';

/// AI Skill 信任管理页（纯 UI，状态全经 Riverpod watch）。
class AISkillsSettingsPage extends ConsumerWidget {
  const AISkillsSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final auroraColors = theme.extension<AuroraColors>();
    final isDark = theme.brightness == Brightness.dark;
    final bg = sectionBg(context);

    // 风险语义色：暗色走 AuroraColors 警告派生，light 保留 M3 stock scheme.error。
    final riskColor =
        isDark && auroraColors != null ? auroraColors.warning : scheme.error;

    final prefs = ref.watch(approvalPreferencesProvider);
    final notifier = ref.read(approvalPreferencesProvider.notifier);
    final skills = ref.watch(skillRegistryProvider).list();

    return NebulaScaffold(
      appBar: const NebulaAppBar(title: Text('AI Skill 信任管理')),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
        children: [
          _sectionTitle(context, '全局模式'),
          Container(
            margin: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            child: NebulaListTile(
              backgroundColor: bg,
              isFirstInGroup: true,
              isLastInGroup: false,
              leading: Icon(Icons.help_outline, color: scheme.onSurfaceVariant),
              title: const Text('每次询问（推荐）'),
              subtitle: const Text('涉及 AI 的 Skill 每次执行前征求同意'),
              trailing: prefs.globalMode == ApprovalGlobalMode.alwaysAsk
                  ? Icon(Icons.check_circle, color: scheme.primary)
                  : null,
              onTap: () => notifier.setGlobalMode(ApprovalGlobalMode.alwaysAsk),
            ),
          ),
          Container(
            margin: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            child: NebulaListTile(
              backgroundColor: bg,
              isFirstInGroup: false,
              isLastInGroup: true,
              leading: Icon(Icons.verified_user, color: scheme.onSurfaceVariant),
              title: const Text('完全信任所有'),
              subtitle: const Text('跳过所有审批弹窗（不推荐）'),
              trailing: prefs.globalMode == ApprovalGlobalMode.trustAll
                  ? Icon(Icons.check_circle, color: scheme.primary)
                  : null,
              onTap: () => notifier.setGlobalMode(ApprovalGlobalMode.trustAll),
            ),
          ),
          AppSpacing.gapLg,
          _sectionTitle(context, '已注册 Skill'),
          ...skills.map(
            (skill) => _SkillTrustTile(
              skill: skill,
              globalMode: prefs.globalMode,
              trusted: prefs.trustedSkills.contains(skill.id),
              bg: bg,
              riskColor: riskColor,
              onTrust: () => notifier.trustSkill(skill.id),
              onUntrust: () => notifier.untrustSkill(skill.id),
            ),
          ),
        ],
      ),
    );
  }

  /// 分组标题（与 SettingsPage 同源样式）。
  Widget _sectionTitle(BuildContext context, String title) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.sm,
      ),
      child: Text(
        title,
        style: Theme.of(context).textTheme.titleSmall?.copyWith(
              color: scheme.primary,
            ),
      ),
    );
  }
}

/// 单个 Skill 的信任状态行。
class _SkillTrustTile extends StatelessWidget {
  final Skill skill;
  final ApprovalGlobalMode globalMode;
  final bool trusted;
  final Color bg;
  final Color riskColor;
  final VoidCallback onTrust;
  final VoidCallback onUntrust;

  const _SkillTrustTile({
    required this.skill,
    required this.globalMode,
    required this.trusted,
    required this.bg,
    required this.riskColor,
    required this.onTrust,
    required this.onUntrust,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final cost = skill.costEstimate;

    final isTrustAll = globalMode == ApprovalGlobalMode.trustAll;
    // trustAll 为全局叠加层：已单独信任的 Skill 标注「已信任（自动通过）」以保留
    // per-skill 信任信息，未单独信任的仅显示「自动通过」。
    final statusText = isTrustAll
        ? (trusted ? '已信任（自动通过）' : '自动通过')
        : (trusted ? '已信任' : '需询问');
    final canAct = !isTrustAll;

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
      child: NebulaListTile(
        backgroundColor: bg,
        isFirstInGroup: false,
        isLastInGroup: false,
        leading: Icon(
          skill.involvesLLM ? Icons.auto_awesome : Icons.chat_bubble_outline,
          color: scheme.onSurfaceVariant,
        ),
        title: Row(
          children: [
            Flexible(
              child: Text(
                '${skill.name} v${skill.version}',
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (skill is ManifestSkill) ...[
              const SizedBox(width: 6),
              // 动态 Skill 标记：由后端 Manifest 下发（Skill 动态化），区别于代码版。
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: scheme.primary.withValues(alpha: 0.12),
                  borderRadius: context.shapeTokens.radiusXs,
                ),
                child: Text(
                  '动态',
                  style: textTheme.labelSmall?.copyWith(color: scheme.primary),
                ),
              ),
            ],
          ],
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(skill.description),
            const SizedBox(height: 2),
            Text(
              '每次约 ${cost.duration.inSeconds}s · ${cost.tokens} token'
              '${skill.involvesLLM ? '' : ' · 不调用 LLM'}',
              style: textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
            if (skill.riskLevel != SkillRiskLevel.low) ...[
              const SizedBox(height: 2),
              Row(
                children: [
                  Icon(Icons.warning_amber_rounded, size: 14, color: riskColor),
                  const SizedBox(width: 4),
                  Text(
                    '风险等级：${_riskLabel(skill.riskLevel)}',
                    style: textTheme.bodySmall?.copyWith(color: riskColor),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 2),
            Row(
              children: [
                Text(
                  '状态：$statusText',
                  style: textTheme.bodySmall?.copyWith(
                    color: trusted || isTrustAll
                        ? scheme.primary
                        : scheme.onSurfaceVariant,
                  ),
                ),
                if (canAct) ...[
                  const SizedBox(width: AppSpacing.sm),
                  if (trusted)
                    TextButton(
                      key: Key('untrust-${skill.id}'),
                      onPressed: onUntrust,
                      child: const Text('取消信任'),
                    )
                  else
                    TextButton(
                      key: Key('trust-${skill.id}'),
                      onPressed: onTrust,
                      child: const Text('永久信任'),
                    ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  static String _riskLabel(SkillRiskLevel risk) => switch (risk) {
        SkillRiskLevel.low => '低',
        SkillRiskLevel.medium => '中',
        SkillRiskLevel.high => '高',
      };
}
