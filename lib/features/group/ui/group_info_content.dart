import 'package:flutter/material.dart';

import '../../../../core/widgets/refreshable_list_view.dart';
import '../../../../core/widgets/nebula_divider.dart';
import '../../../core/theme/app_elevation.dart';
import '../../../core/theme/app_spacing.dart';
import '../data/models/group_model.dart';
import '../providers/group_info_view_model.dart';
import 'group_member_tile.dart';

/// 群信息页面主体内容 Widget。
///
/// 包含群基本信息头像/名称/人数、成员列表、操作按钮（邀请/踢出/退出）。
/// 从 [GroupInfoPage] 中提取以减少主文件行数。
class GroupInfoContent extends StatelessWidget {
  final GroupModel group;
  final List<GroupMemberModel> members;
  final bool isOwner;
  final int currentUserId;
  final bool isOperating;
  final String? operatingMessage;
  final GroupInfoPageNotifier vm;
  final ThemeData theme;
  final Future<bool> Function() onRefresh;
  final VoidCallback onInviteMembers;
  final void Function(String) onEditName;
  final void Function(int, String) onKick;
  final void Function(String) onLeave;
  final VoidCallback onEnterChat;

  const GroupInfoContent({
    super.key,
    required this.group,
    required this.members,
    required this.isOwner,
    required this.currentUserId,
    this.isOperating = false,
    this.operatingMessage,
    required this.vm,
    required this.theme,
    required this.onRefresh,
    required this.onInviteMembers,
    required this.onEditName,
    required this.onKick,
    required this.onLeave,
    required this.onEnterChat,
  });

  @override
  Widget build(BuildContext context) {
    // 仅返回内容 body，Scaffold/AppBar 由父级 GroupInfoPage 统一管理，避免嵌套 Scaffold 双重 AppBar。
    return RefreshableListView(
      showDesktopButton: false, // AppBar 已有刷新按钮
      onRefresh: onRefresh,
      isEmpty: false,
      // 统一滚动容器：外层 CustomScrollView + 内层 SliverList 承载成员列表，
      // 取代原先「外层 ListView + 内层 ListView(shrinkWrap)」的双滚动容器，
      // 避免内层 shrinkWrap 强制测量全部子项造成的布局抖动（U4）。
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                children: [
                  Container(
                    // 暗色极光：群 hero 头像（资料页顶部）外裹品牌主色光晕，
                    // 与欢迎页/个人中心 hero 头像语言统一。
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      boxShadow: AppElevation.glow(
                        theme.colorScheme.primary,
                        opacity: 0.35,
                        blur: 22,
                        spread: 0,
                      ),
                    ),
                    child: CircleAvatar(
                      radius: 40,
                      backgroundColor: theme.colorScheme.primaryContainer,
                      child: Text(
                        group.name.isNotEmpty
                            ? group.name[0].toUpperCase()
                            : '?',
                        style: theme.textTheme.headlineMedium,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(group.name, style: theme.textTheme.titleLarge),
                  const SizedBox(height: 4),
                  Text(
                    '${group.memberCount} 位成员',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SliverToBoxAdapter(child: Divider()),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.lg,
                vertical: AppSpacing.sm,
              ),
              child: Text(
                '群成员',
                style: theme.textTheme.titleSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
          // 成员列表：SliverList.builder（等价于 ListView.builder 的懒构建，
          // 与外层 CustomScrollView 共享同一滚动上下文，无需 NeverScrollableScrollPhysics）。
          // 成员 tile 之间用 NebulaDivider 视觉同源；SliverList 没有
          // .separated 变体，在 itemBuilder 内 Column 包裹即可（不影响虚拟化，
          // SliverList 按 Column 总高度累加 itemExtent）。section divider
          // （line 102/132 的 SliverToBoxAdapter(Divider())）保持 stock，
          // 因为它们是区块分隔而非 tile 分隔。
          SliverList.builder(
            itemCount: members.length,
            itemBuilder: (context, index) {
              final m = members[index];
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (index > 0) const NebulaDivider(),
                  GroupMemberTile(
                    member: m,
                    isCurrentUser: m.uid == currentUserId,
                    onKick: isOwner && m.uid != currentUserId && !isOperating
                        ? () => onKick(m.uid, m.display)
                        : null,
                  ),
                ],
              );
            },
          ),
          const SliverToBoxAdapter(child: Divider()),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                children: [
                  SizedBox(
                    width: double.infinity,
                    // 主 CTA「进入群聊」外裹品牌主色光晕，呼应 home 主 CTA /
                    // 聊天发送按钮品牌语言。borderRadius 取 20 近似 M3
                    // FilledButton 体育场形，使投影与按钮外形贴合。
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(
                          AppSpacing.radiusLg,
                        ),
                        boxShadow: AppElevation.glow(
                          theme.colorScheme.primary,
                          opacity: 0.35,
                          blur: 18,
                        ),
                      ),
                      child: FilledButton.icon(
                        // 进行中(踢人/邀请/退出)禁用，避免 pop 触发 Notifier dispose 取消进行中的操作。
                        onPressed: isOperating ? null : onEnterChat,
                        icon: const Icon(Icons.chat_outlined),
                        label: const Text('进入群聊'),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: isOperating ? null : onInviteMembers,
                      icon: const Icon(Icons.person_add),
                      label: const Text('邀请好友'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: isOperating ? null : () => onLeave(group.name),
                      icon: Icon(
                        Icons.exit_to_app,
                        color: theme.colorScheme.error,
                      ),
                      label: Text(
                        '退出群聊',
                        style: TextStyle(color: theme.colorScheme.error),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
