import 'package:flutter/material.dart';
import 'package:nebula_flutter/core/services/llm/approval/approval_manager.dart';
import 'package:nebula_flutter/core/services/llm/core/skill.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';

/// 人工审批弹窗（Phase 1b D2，Phase 4 升级三按钮）。
///
/// 展示 Skill 元信息 + 成本 + 风险 + 输入预览，提供「拒绝」/「允许一次」/「永久信任」
/// 三动作，结果经 [Navigator.pop] 回传 [ApprovalDecision]。遵循 dialog-dismiss-policy：
/// 点击遮罩/返回键默认 pop(null)，调用方映射为 [ApprovalRejected]。
class ApprovalDialog extends StatelessWidget {
  final SkillCall call;
  final void Function(ApprovalDecision) onResult;

  const ApprovalDialog({
    super.key,
    required this.call,
    required this.onResult,
  });

  @override
  Widget build(BuildContext context) {
    final skill = call.skill;
    final scheme = Theme.of(context).colorScheme;
    final auroraColors = Theme.of(context).extension<AuroraColors>();
    final isDark = scheme.brightness == Brightness.dark;
    final textTheme = Theme.of(context).textTheme;
    // 风险语义色：暗色走 AuroraColors 警告派生，light 保留 M3 stock scheme.error。
    final riskColor =
        isDark && auroraColors != null ? auroraColors.warning : scheme.error;

    return AlertDialog(
      title: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            _riskIcon(skill.riskLevel),
            color: _riskColor(skill.riskLevel, scheme, auroraColors, isDark),
          ),
          const SizedBox(width: 8),
          const Text('允许 AI 调用 Skill'),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${skill.name} v${skill.version}', style: textTheme.titleSmall),
          const SizedBox(height: 4),
          Text(skill.description, style: textTheme.bodySmall),
          const SizedBox(height: 8),
          Text(
            '预计耗时 ${skill.costEstimate.duration.inSeconds}s · '
            '预计 ${skill.costEstimate.tokens} token',
            style: textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
          if (skill.riskLevel != SkillRiskLevel.low) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(Icons.warning_amber_rounded, size: 16, color: riskColor),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    '风险等级：${_riskLabel(skill.riskLevel)}',
                    style: textTheme.bodySmall?.copyWith(color: riskColor),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: isDark && auroraColors != null
                  ? auroraColors.onDeep.withValues(alpha: 0.08)
                  : scheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(_previewInput(call.input), style: textTheme.bodySmall),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => onResult(const ApprovalRejected()),
          child: const Text('拒绝'),
        ),
        FilledButton(
          onPressed: () => onResult(const ApprovalApproved()),
          style: isDark && auroraColors != null
              ? FilledButton.styleFrom(backgroundColor: auroraColors.aurora)
              : null,
          child: const Text('允许一次'),
        ),
        FilledButton(
          onPressed: () => onResult(const ApprovalApproved(trustForever: true)),
          style: isDark && auroraColors != null
              ? FilledButton.styleFrom(backgroundColor: auroraColors.warning)
              : null,
          child: const Text('永久信任'),
        ),
      ],
    );
  }

  /// 输入预览摘要：优先 text 字段，否则取首个非空值，再否则「(无输入)」；
  /// 截断至 200 字符防大 payload 撑爆弹窗。
  static String _previewInput(Map<String, dynamic> input) {
    String? pick;
    final text = input['text'];
    if (text is String && text.isNotEmpty) {
      pick = text;
    } else {
      for (final v in input.values) {
        if (v == null) continue;
        final s = v is String ? v : v.toString();
        if (s.isNotEmpty) {
          pick = s;
          break;
        }
      }
    }
    if (pick == null || pick.isEmpty) return '(无输入)';
    const limit = 200;
    return pick.length <= limit ? pick : '${pick.substring(0, limit)}…';
  }

  static IconData _riskIcon(SkillRiskLevel risk) {
    return switch (risk) {
      SkillRiskLevel.low => Icons.shield_outlined,
      SkillRiskLevel.medium => Icons.shield_outlined,
      SkillRiskLevel.high => Icons.warning_amber_rounded,
    };
  }

  static Color _riskColor(
    SkillRiskLevel risk,
    ColorScheme scheme,
    AuroraColors? auroraColors,
    bool isDark,
  ) {
    if (risk == SkillRiskLevel.high) return scheme.error;
    return isDark && auroraColors != null ? auroraColors.aurora : scheme.primary;
  }

  static String _riskLabel(SkillRiskLevel risk) {
    return switch (risk) {
      SkillRiskLevel.low => '低',
      SkillRiskLevel.medium => '中',
      SkillRiskLevel.high => '高',
    };
  }
}
