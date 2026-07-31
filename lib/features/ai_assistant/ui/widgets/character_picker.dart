import 'package:flutter/material.dart';

import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';
import 'package:nebula_flutter/core/theme/section_bg.dart';
import 'package:nebula_flutter/core/widgets/nebula_avatar.dart';
import 'package:nebula_flutter/core/widgets/nebula_sheet.dart';
import 'package:nebula_flutter/features/ai_assistant/data/models/assistant_session_model.dart';

/// 角色选择底部弹窗。
///
/// 软分组（plan 极光主题 C）：所有角色 tile 共享 [groupColor] + 圆角归属
/// 形成 M3 软分组容器，替代原 [NebulaDivider.indent(64)] 硬分割线。
class CharacterPicker extends StatelessWidget {
  final List<AssistantPersona> characters;
  final String? currentId;
  final void Function(AssistantPersona persona) onSelect;
  final VoidCallback? onCreateTap;
  final void Function(AssistantPersona persona)? onEditTap;
  final void Function(AssistantPersona persona)? onDeleteTap;

  const CharacterPicker({
    super.key,
    required this.characters,
    required this.currentId,
    required this.onSelect,
    this.onCreateTap,
    this.onEditTap,
    this.onDeleteTap,
  });

  @override
  Widget build(BuildContext context) {
    // 暗色下走 onDeep@0.06 派生（与极光场 seedDeep 协调），light 保持
    // surfaceContainerLow @ surfaceScrim。详见 sectionBg 文档。
    final groupColor = sectionBg(context);

    // 通过 [NebulaSheet.draggableHalfPanel] 展示，标题与底部按钮由 caller
    // 传 title/bottom 参数；本组件只返角色列表。面板内容区为有界高度，故此处
    // 用 SingleChildScrollView 自行承接超长滚动（不可依赖面板再包 SCSV，
    // 否则会破坏其他使用 Expanded 的面板）。
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ...characters.map(
            (role) => _CharacterTile(
              role: role,
              isCurrent: role.id == currentId,
              isFirstInGroup: role == characters.first,
              isLastInGroup: role == characters.last,
              groupColor: groupColor,
              onSelect: () {
                onSelect(role);
                Navigator.of(context).pop();
              },
              onLongPress: role.isBuiltin
                  ? null
                  : () => _showRoleActions(context, role),
            ),
          ),
        ],
      ),
    );
  }

  void _showRoleActions(BuildContext context, AssistantPersona role) {
    final scheme = Theme.of(context).colorScheme;
    NebulaSheet.show<void>(
      context: context,
      builder: (ctx, close) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.edit),
              title: const Text('编辑'),
              onTap: () {
                close();
                onEditTap?.call(role);
              },
            ),
            ListTile(
              leading: Icon(Icons.delete, color: scheme.error),
              title: Text('删除', style: TextStyle(color: scheme.error)),
              onTap: () {
                close();
                onDeleteTap?.call(role);
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// 角色列表项（plan 极光主题 C 软分组）。
///
/// 与 [NebulaListTile] 不同：本组件需要 ListTile 的 `onLongPress` /
/// 紧凑间距等语义，所以自管 InkWell + Material + 自定义圆角归属。
/// 软分组底色（[groupColor]）+ 圆角归属（[isFirstInGroup] /
/// [isLastInGroup]）由调用方传入。
class _CharacterTile extends StatelessWidget {
  final AssistantPersona role;
  final bool isCurrent;
  final bool isFirstInGroup;
  final bool isLastInGroup;
  final Color? groupColor;
  final VoidCallback onSelect;
  final VoidCallback? onLongPress;

  const _CharacterTile({
    required this.role,
    required this.isCurrent,
    required this.isFirstInGroup,
    required this.isLastInGroup,
    required this.groupColor,
    required this.onSelect,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    // 选中 CTA 全栈级派生：暗色下走 auroraColors.aurora
    // （与 DetectedModelCard「已加载」chip / friend_request 接受 icon 同源），
    // light 保持 M3 规范 primary。
    final auroraColors = theme.extension<AuroraColors>();
    final isDark = theme.brightness == Brightness.dark;

    // 软分组（plan 极光主题 C）：圆角归属由 [isFirstInGroup] / [isLastInGroup]
    // 决定；与 [groupColor] 配合形成 M3 软分组容器，替代 [NebulaDivider.indent]
    // 硬分割线。
    final radius = BorderRadius.only(
      topLeft: isFirstInGroup
          ? const Radius.circular(AppSpacing.radiusMd)
          : Radius.zero,
      topRight: isFirstInGroup
          ? const Radius.circular(AppSpacing.radiusMd)
          : Radius.zero,
      bottomLeft: isLastInGroup
          ? const Radius.circular(AppSpacing.radiusMd)
          : Radius.zero,
      bottomRight: isLastInGroup
          ? const Radius.circular(AppSpacing.radiusMd)
          : Radius.zero,
    );

    return Material(
      color: groupColor ?? Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: radius),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onSelect,
        onLongPress: onLongPress,
        child: ListTile(
          leading: NebulaAvatar(
            radius: 22,
            glowOpacity: 0.28,
            glowBlur: 16,
            glowSpread: -6,
            initials: role.avatarEmoji,
            textStyle: const TextStyle(fontSize: 20),
          ),
          title: Text(role.name),
          subtitle: Text(
            role.description,
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          trailing: isCurrent
              ? Icon(
                  Icons.check,
                  color: isDark && auroraColors != null
                      ? auroraColors.aurora
                      : scheme.primary,
                )
              : null,
        ),
      ),
    );
  }
}
