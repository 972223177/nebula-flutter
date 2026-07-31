import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:nebula_flutter/core/constants/route_paths.dart';
import 'package:nebula_flutter/core/services/local/database_provider.dart';
import 'package:nebula_flutter/core/widgets/empty_state.dart';
import 'package:nebula_flutter/core/widgets/nebula_avatar.dart';
import 'package:nebula_flutter/core/widgets/nebula_refreshable.dart';
import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/widgets/nebula_scaffold.dart';
import 'package:nebula_flutter/core/widgets/shimmer_list.dart';
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart' show tokenManagerProvider;
import 'package:nebula_flutter/features/conversation/data/models/conversation_model.dart';
import 'package:nebula_flutter/features/conversation/ui/conversation_tile.dart';

/// 群组列表 Provider（从 Drift 读取 type=ConversationType.GROUP 的会话）。
final userGroupsProvider = StreamProvider.autoDispose<List<ConversationModel>>(
  (ref) {
    final userId =
        ref.read(tokenManagerProvider).getCurrentUserId()?.toString() ?? '0';
    return ref.watch(conversationsDaoProvider).watchGroups(userId);
  },
);

/// 我的群组页 — 从 DB 读取群组会话列表。
///
/// 分组视觉（容器底色 + 圆角归属）现已由 [NebulaGroup] 统一管理，
/// 替代原每行 [NebulaDivider] 硬分割线。
class GroupListPage extends ConsumerWidget {
  const GroupListPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groupsAsync = ref.watch(userGroupsProvider);
    final scheme = Theme.of(context).colorScheme;

    return NebulaScaffold(
      appBar: AppBar(
        title: const Text('我的群组'),
        actions: [
          IconButton(
            icon: const Icon(Icons.group_add_outlined),
            tooltip: '创建群聊',
            onPressed: () => context.push(RoutePaths.createGroup),
          ),
        ],
      ),
      body: groupsAsync.when(
        loading: () => ShimmerList(
          itemCount: 6,
          builder: (_) => ListTile(
            leading: NebulaAvatar(
              radius: 22,
              glowOpacity: 0,
              backgroundColor: scheme.surfaceContainerHighest,
            ),
            title: Container(
              width: 120,
              height: 14,
              color: scheme.surfaceContainerHighest,
            ),
          ),
        ),
        error: (e, _) =>
            EmptyState(icon: Icons.error_outline, message: '加载失败: $e'),
        data: (groups) {
          if (groups.isEmpty) {
            return const EmptyState(
              icon: Icons.group_outlined,
              message: '暂无群组',
            );
          }
          return NebulaRefreshable(
            child: ListView.builder(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
              itemCount: groups.length,
              itemBuilder: (context, index) {
                final g = groups[index];
                final isFirst = index == 0;
                final isLast = index == groups.length - 1;
                return Container(
                  margin: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                  child: ConversationTile(
                    key: ValueKey(g.conversationId),
                    conversation: g,
                    isFirstInGroup: isFirst,
                    isLastInGroup: isLast,
                    // 点击 tile 进入群信息页（与联系人列表点击联系人进 profile 同一范式），
                    // 而非直达群聊；群信息页内再按需「进入群聊」。
                    onTap: () => context.push(
                      RoutePaths.groupInfo.replaceFirst(
                        ':groupId',
                        g.conversationId,
                      ),
                    ),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}
