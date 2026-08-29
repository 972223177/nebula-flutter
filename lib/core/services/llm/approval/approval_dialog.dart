import 'package:flutter/material.dart';
import 'package:nebula_flutter/core/services/llm/approval/approval_manager.dart';
import 'package:nebula_flutter/core/services/llm/core/skill.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';

/// 人工审批弹窗（Phase 1b D2，Phase 4 升级三按钮）。
///
/// 展示 Skill 元信息 + 成本 + 风险 + 输入预览，提供「拒绝」/「允许一次」/「永久信任」
/// 三动作，结果经 [ApprovalDialogController.onResult] 回调返回（非函数返回值）。
/// 遵循 dialog-dismiss-policy：点击遮罩/返回键默认 pop(null)，调用方映射为
/// [ApprovalRejected]。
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
      // 2026-08-29 修复：AlertDialog.actions 默认 ButtonBar 在窄屏（mobile）自动
      // 纵向堆叠，与 desktop 横向不一致。改 OverflowBar：横向优先（与 desktop
      // 一致），仅当空间不足才换行（不溢出），三按钮在窄屏下也保持可读。
      actions: [
        // 2026-08-29 修复：AlertDialog.actions 默认 ButtonBar 在窄屏（mobile）
        // 自动纵向堆叠成三行，与 desktop 横向不一致。改 FittedBox + Row：
        // **始终横向一行**，窄屏等比缩放（scaleDown 不裁剪、不换行、不溢出）。
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerRight,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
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
          ),
        ),
      ],
    );
  }

  // 优先展示的可读业务文案字段。
  static const _readableKeys = [
    'text',
    'description',
    'query',
    'content',
    'message',
    'prompt',
  ];

  // 敏感字段：预览时一律跳过，避免审批弹窗泄露凭证 / 令牌类入参（IN-04）。
  static const _sensitiveKeys = {
    'token',
    'tokens',
    'password',
    'secret',
    'apikey',
    'api_key',
    'authorization',
    'auth',
    'cookie',
    'session',
  };

  /// 输入预览摘要：优先可读业务文案字段（text/description/...），否则取首个非空、
  /// 非敏感的字符串字段；跳过敏感字段（token/password/...）避免泄露凭证类入参。
  /// 无可读内容时返回「(无输入)」，截断至 200 字符防大 payload 撑爆弹窗。
  static String _previewInput(Map<String, dynamic> input) {
    String? pick;
    // 1) 优先可读业务文案字段。
    for (final key in _readableKeys) {
      final v = input[key];
      if (v is String && v.trim().isNotEmpty) {
        pick = v.trim();
        break;
      }
    }
    // 2) 兜底：首个非空、非敏感的字符串字段，绝不回退到 args.toString() 以免泄露。
    if (pick == null) {
      for (final entry in input.entries) {
        if (_sensitiveKeys.contains(entry.key.toLowerCase())) continue;
        final v = entry.value;
        if (v is String && v.trim().isNotEmpty) {
          pick = v.trim();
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
      // low 与 medium 用不同图标区分（原共用 shield 无法辨识）。
      SkillRiskLevel.low => Icons.check_circle_outline,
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
