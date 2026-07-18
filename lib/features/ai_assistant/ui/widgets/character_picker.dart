import 'package:flutter/material.dart';

import '../../../../core/theme/app_elevation.dart';
import '../../../../core/theme/app_opacity.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../ai_assistant/data/models/character_role.dart';

/// 角色选择底部弹窗。
///
/// 软分组（plan 极光主题 C）：所有角色 tile 共享 [groupColor] + 圆角归属
/// 形成 M3 软分组容器，替代原 [NebulaDivider.indent(64)] 硬分割线。
class CharacterPicker extends StatelessWidget {
  final List<CharacterRole> characters;
  final String currentId;
  final void Function(CharacterRole role) onSelect;
  final VoidCallback? onCreateTap;
  final void Function(CharacterRole role)? onEditTap;
  final void Function(CharacterRole role)? onDeleteTap;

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
    final scheme = Theme.of(context).colorScheme;
    final groupColor = scheme.surfaceContainerLow.withValues(alpha: AppOpacity.surfaceScrim);

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.5,
      maxChildSize: 0.6,
      builder: (context, scrollController) {
        return Container(
          decoration: BoxDecoration(
            color: scheme.surface,
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(AppSpacing.radiusXl),
            ),
          ),
          child: Column(
            children: [
              // Handle
              Container(
                margin: const EdgeInsets.only(top: AppSpacing.sm),
                width: 32,
                height: 4,
                decoration: BoxDecoration(
                  color: scheme.onSurfaceVariant.withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(AppSpacing.radiusXxs),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.xl,
                  AppSpacing.xl,
                  AppSpacing.md,
                  AppSpacing.md,
                ),
                child: Text(
                  '选择角色',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              Expanded(
                child: ListView.builder(
                  controller: scrollController,
                  itemCount: characters.length,
                  itemBuilder: (context, index) {
                    final role = characters[index];
                    final isLast = index == characters.length - 1;
                    return _CharacterTile(
                      role: role,
                      isCurrent: role.id == currentId,
                      isFirstInGroup: index == 0,
                      isLastInGroup: isLast,
                      groupColor: groupColor,
                      onSelect: () {
                        onSelect(role);
                        Navigator.of(context).pop();
                      },
                      onLongPress: role.isBuiltin
                          ? null
                          : () => _showRoleActions(context, role),
                    );
                  },
                ),
              ),
              if (onCreateTap != null)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.xxl,
                    vertical: AppSpacing.sm,
                  ),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton.tonal(
                      onPressed: onCreateTap,
                      child: const Text('＋ 自定义角色'),
                    ),
                  ),
                ),
              SizedBox(
                height: MediaQuery.of(context).padding.bottom + AppSpacing.sm,
              ),
            ],
          ),
        );
      },
    );
  }

  void _showRoleActions(BuildContext context, CharacterRole role) {
    showModalBottomSheet(
      context: context,
      // ★ 必须 useRootNavigator: true(同 NebulaSheet,见 nebula_sheet.dart 注释)
      useRootNavigator: true,
      isDismissible: true,
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.edit),
              title: const Text('编辑'),
              onTap: () {
                Navigator.of(context).pop();
                onEditTap?.call(role);
              },
            ),
            ListTile(
              leading: Icon(
                Icons.delete,
                color: Theme.of(context).colorScheme.error,
              ),
              title: Text(
                '删除',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
              onTap: () {
                Navigator.of(context).pop();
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
  final CharacterRole role;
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
          leading: Container(
            // 暗色极光：角色头像外裹品牌主色微光，与交流页头像统一。
            // 小头像(44dp)用 spread:0 让光晕外扩，避免默认 -6 收缩在暗色下不可见。
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              boxShadow: AppElevation.glow(
                scheme.primary,
                opacity: 0.4,
                blur: 16,
                spread: 0,
              ),
            ),
            child: CircleAvatar(
              radius: 22,
              backgroundColor: scheme.primaryContainer,
              child: Text(
                role.icon,
                style: const TextStyle(fontSize: 20),
              ),
            ),
          ),
          title: Text(role.name),
          subtitle: Text(
            role.description,
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          trailing: isCurrent
              ? Icon(Icons.check, color: scheme.primary)
              : null,
        ),
      ),
    );
  }
}
