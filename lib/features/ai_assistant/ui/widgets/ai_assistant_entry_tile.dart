import 'package:flutter/material.dart';

import '../../../../core/theme/app_elevation.dart';
import '../../../../core/theme/app_text.dart';
import '../../../../core/theme/app_opacity.dart';
import '../../../../core/theme/aurora_colors.dart';
import '../../../../core/widgets/nebula_list_tile.dart';

/// 会话列表中的 AI 助手虚拟条目（固定第 1 条，M3 tonal 风格）。
class AiAssistantEntryTile extends StatelessWidget {
  final VoidCallback onTap;

  /// 是否处于准备/加载态：为 true 时禁用点击并展示进度指示，提示用户正在准备。
  final bool loading;
  final bool isFirstInGroup;
  final bool isLastInGroup;

  const AiAssistantEntryTile({
    super.key,
    required this.onTap,
    this.loading = false,
    this.isFirstInGroup = false,
    this.isLastInGroup = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final auroraColors = Theme.of(context).extension<AuroraColors>();
    // 软分组底色：暗色下用 onDeep@0.06 派生（与极光场 seedDeep 协调），
    // light 保持 surfaceContainerLow @ surfaceScrim。
    final isDark = theme.brightness == Brightness.dark;
    final bg = isDark && auroraColors != null
        ? auroraColors.onDeep.withValues(alpha: 0.06)
        : scheme.surfaceContainerLow.withValues(alpha: AppOpacity.surfaceScrim);

    return NebulaListTile(
      backgroundColor: bg,
      isFirstInGroup: isFirstInGroup,
      isLastInGroup: isLastInGroup,
      leading: Container(
        // 极光渐变发光头像，与登录页品牌徽章呼应，强化暗色极光语言。
        width: 52,
        height: 52,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          gradient: auroraColors!.auroraGradient,
          shape: BoxShape.circle,
          boxShadow: AppElevation.glow(
            auroraColors.aurora,
            opacity: 0.4,
            blur: 16,
          ),
        ),
        child: const Text('🤖', style: TextStyle(fontSize: 22)),
      ),
      title: Text(
        'Nebula 助手',
        style: theme.textTheme.titleMedium?.copyWith(
          fontWeight: FontWeight.w500,
        ),
      ),
      subtitle: Text(
        '你的 AI 聊天伙伴',
        style: AppText.muted(scheme),
      ),
      trailing: loading
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Icon(Icons.chevron_right, color: scheme.onSurfaceVariant),
      onTap: loading ? null : onTap,
    );
  }
}
