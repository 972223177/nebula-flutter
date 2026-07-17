import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/route_paths.dart';
import '../../../core/services/local/database_provider.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/nebula_divider.dart';
import '../../../core/widgets/nebula_list_view.dart';
import '../../../core/widgets/nebula_scaffold.dart';
import '../../../core/widgets/shimmer_list.dart';
import '../../auth/providers/auth_provider.dart' show tokenManagerProvider;
import '../../conversation/data/models/conversation_model.dart';
import '../../conversation/ui/conversation_tile.dart';

/// 群组列表 Provider（从 Drift 读取 type='group' 的会话）。
final userGroupsProvider = StreamProvider.autoDispose<List<ConversationModel>>((
  ref,
) {
  final userId =
      ref.read(tokenManagerProvider).getCurrentUserId()?.toString() ?? '0';
  return ref.watch(conversationsDaoProvider).watchGroups(userId);
});

/// 我的群组页 — 从 DB 读取群组会话列表。
class GroupListPage extends ConsumerWidget {
  const GroupListPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groupsAsync = ref.watch(userGroupsProvider);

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
            leading: CircleAvatar(
              radius: 22,
              backgroundColor: Theme.of(
                context,
              ).colorScheme.surfaceContainerHighest,
            ),
            title: Container(
              width: 120,
              height: 14,
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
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
            child: ListView.separated(
              itemCount: groups.length,
              separatorBuilder: (_, _) => const NebulaDivider(),
              itemBuilder: (context, index) {
                final g = groups[index];
                return ConversationTile(
                  key: ValueKey(g.conversationId),
                  conversation: g,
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
