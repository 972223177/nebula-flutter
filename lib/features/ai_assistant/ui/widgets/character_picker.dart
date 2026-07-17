import 'package:flutter/material.dart';

import '../../../../core/theme/app_elevation.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/nebula_divider.dart';
import '../../../ai_assistant/data/models/character_role.dart';

/// 角色选择底部弹窗。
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
                child: ListView.separated(
                  controller: scrollController,
                  itemCount: characters.length,
                  // 极光渐变 hairline divider，padding.left=64 与 leading 头像
                  // (radius 22 = 44dp + 20dp 间距) 视觉对齐；保持与原 stock
                  // Divider(indent: 64) 的对齐基线。
                  separatorBuilder: (_, _) =>
                      const NebulaDivider(padding: EdgeInsets.only(left: 64)),
                  itemBuilder: (context, index) {
                    final role = characters[index];
                    return ListTile(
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
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      trailing: role.id == currentId
                          ? Icon(Icons.check, color: scheme.primary)
                          : null,
                      onTap: () {
                        onSelect(role);
                        Navigator.of(context).pop();
                      },
                      onLongPress: role.isBuiltin
                          ? null
                          : () {
                              _showRoleActions(context, role);
                            },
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
