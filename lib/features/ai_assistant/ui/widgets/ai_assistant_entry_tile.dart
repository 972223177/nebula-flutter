import 'package:flutter/material.dart';

import 'package:nebula_flutter/core/theme/app_elevation.dart';
import 'package:nebula_flutter/core/theme/app_text.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';
import 'package:nebula_flutter/core/theme/section_bg.dart';
import 'package:nebula_flutter/core/widgets/nebula_list_tile.dart';

/// 会话列表中的 AI 助手虚拟条目（固定第 1 条，M3 tonal 风格）。
///
/// - **点击条目主体** → 进入 AI 助手页（[onTap]）；
/// - **点击头像** → 切换人格（[onPersonaTap]），头像展示当前人格 emoji，
///   切换人格不依赖进入页面、不触发本地模型加载。
class AiAssistantEntryTile extends StatelessWidget {
  final VoidCallback onTap;

  /// 点击头像切换人格（null 时头像不可点，如 loading 态）。
  final VoidCallback? onPersonaTap;

  /// 当前人格 emoji（展示于发光头像）。
  final String personaEmoji;

  /// 副标题（消息概要位）：显示默认 AI 会话最近消息 / 引导文案，
  /// 与普通会话 tile 的 lastMessagePreview 语义一致。
  final String subtitle;

  /// 是否处于准备/加载态：为 true 时禁用点击并展示进度指示，提示用户正在准备。
  final bool loading;
  final bool isFirstInGroup;
  final bool isLastInGroup;

  const AiAssistantEntryTile({
    super.key,
    required this.onTap,
    this.onPersonaTap,
    this.personaEmoji = '🤖',
    this.subtitle = '开始和 Nebula 助手聊天',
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
    final bg = sectionBg(context);

    return NebulaListTile(
      backgroundColor: bg,
      isFirstInGroup: isFirstInGroup,
      isLastInGroup: isLastInGroup,
      leading: GestureDetector(
        onTap: loading ? null : onPersonaTap,
        child: Container(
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
          child: Text(personaEmoji, style: const TextStyle(fontSize: 22)),
        ),
      ),
      title: Text(
        'Nebula 助手',
        style: theme.textTheme.titleMedium?.copyWith(
          fontWeight: FontWeight.w500,
        ),
      ),
      subtitle: Text(
        subtitle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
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
