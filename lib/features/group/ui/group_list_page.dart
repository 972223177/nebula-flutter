import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/route_paths.dart';
import '../../../core/services/local/database_provider.dart';
import '../../../core/theme/app_opacity.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/nebula_avatar.dart';
import '../../../core/widgets/nebula_list_view.dart';
import '../../../core/widgets/nebula_scaffold.dart';
import '../../../core/widgets/shimmer_list.dart';
import '../../auth/providers/auth_provider.dart' show tokenManagerProvider;
import '../../conversation/data/models/conversation_model.dart';
import '../../conversation/ui/conversation_tile.dart';

/// 群组列表 Provider（从 Drift 读取 type='group' 的会话）。
final userGroupsProvider = StreamProvider.autoDispose<List<ConversationModel>>(
  (ref) {
    final userId =
        ref.read(tokenManagerProvider).getCurrentUserId()?.toString() ?? '0';
    return ref.watch(conversationsDaoProvider).watchGroups(userId);
  },
);

/// 我的群组页 — 从 DB 读取群组会话列表。
///
/// 软分组（plan 极光主题 C）：所有群组 tile 共享 [groupColor] + 圆角归属
/// 形成 M3 软分组容器，替代原 [ListView.separated] + [NebulaDivider] 硬
/// 分割线。
class GroupListPage extends ConsumerWidget {
  const GroupListPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groupsAsync = ref.watch(userGroupsProvider);
    final scheme = Theme.of(context).colorScheme;
    final groupColor = scheme.surfaceContainerLow.withValues(alpha: AppOpacity.surfaceScrim);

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
          return NebulaListView(
            child: ListView.builder(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
              itemCount: groups.length,
              itemBuilder: (context, index) {
                final g = groups[index];
                final isLast = index == groups.length - 1;
                return ConversationTile(
                  key: ValueKey(g.conversationId),
                  conversation: g,
                  isFirstInGroup: index == 0,
                  isLastInGroup: isLast,
                  groupColor: groupColor,
                  onTap: () => context.push(
                    '${RoutePaths.conversations}/${g.conversationId}',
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
