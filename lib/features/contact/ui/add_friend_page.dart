import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/widgets/shimmer_list.dart';
import '../../../core/widgets/top_notification.dart';
import '../providers/add_friend_view_model.dart';

/// 添加好友页（纯 UI）。
///
/// 搜索用户 → 批量查关系 → 显示操作按钮。
/// 服务端判断关系状态，跨设备一致。
class AddFriendPage extends ConsumerStatefulWidget {
  const AddFriendPage({super.key});

  @override
  ConsumerState<AddFriendPage> createState() => _AddFriendPageState();
}

class _AddFriendPageState extends ConsumerState<AddFriendPage> {
  final _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(addFriendViewModelProvider);
    final vm = ref.read(addFriendViewModelProvider.notifier);
    final theme = Theme.of(context);

    ref.listen<AddFriendPageState>(addFriendViewModelProvider, (prev, next) {
      if (next is AddFriendPageSearchError &&
          prev is! AddFriendPageSearchError) {
        TopNotification.showErrorCtx(context, next.message);
      }
      if (next is AddFriendPageResults) {
        if (next.errorMessage != null) {
          final prevError =
              prev is AddFriendPageResults ? prev.errorMessage : null;
          if (next.errorMessage != prevError) {
            TopNotification.showErrorCtx(context, next.errorMessage!);
            vm.clearError();
          }
        }
        if (next.successMessage != null) {
          final prevSuccess =
              prev is AddFriendPageResults ? prev.successMessage : null;
          if (next.successMessage != prevSuccess) {
            TopNotification.showSuccess(next.successMessage!);
            vm.clearSuccess();
          }
        }
      }
    });

    return Scaffold(
      appBar: AppBar(title: const Text('添加好友')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              controller: _searchController,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => FocusScope.of(context).unfocus(),
              decoration: InputDecoration(
                hintText: '搜索用户名...',
                prefixIcon: const Icon(Icons.search),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onChanged: vm.onSearchChanged,
              onTapOutside: (_) => FocusScope.of(context).unfocus(),
            ),
          ),
          switch (state) {
            AddFriendPageIdle() => const SizedBox.shrink(),
            AddFriendPageSearching() =>
              const ShimmerSearchResults(itemCount: 5),
            AddFriendPageSearchError() => const SizedBox.shrink(),
            AddFriendPageResults(:final users, :final addingUid) =>
              users.isEmpty
                  ? const Center(child: Text('未找到用户'))
                  : Expanded(
                      child: ListView.builder(
                        itemCount: users.length,
                        itemBuilder: (context, index) {
                          final user = users[index];
                          final uid = user.uid.toInt();
                          final isAdding = addingUid == uid;
                          final trailing = _buildTrailing(
                              theme, state, uid, isAdding, vm);
                          return ListTile(
                            leading: CircleAvatar(
                              backgroundColor:
                                  theme.colorScheme.primaryContainer,
                              child: Text(
                                (user.displayName.isNotEmpty
                                        ? user.displayName[0]
                                        : '?')
                                    .toUpperCase(),
                              ),
                            ),
                            title: Text(user.displayName.isNotEmpty
                                ? user.displayName
                                : user.username),
                            trailing: trailing,
                          );
                        },
                      ),
                    ),
          },
        ],
      ),
    );
  }

  Widget _buildTrailing(ThemeData theme, AddFriendPageResults state, int uid,
      bool isAdding, AddFriendNotifier vm) {
    if (isAdding) {
      return const SizedBox(
        width: 20,
        height: 20,
        child: CircularProgressIndicator(strokeWidth: 2),
      );
    }
    if (state.isFriend(uid)) {
      return TextButton(
        onPressed: null,
        child: Text('已是好友',
            style: TextStyle(color: theme.colorScheme.outline)),
      );
    }
    if (state.isRequestSent(uid)) {
      return TextButton(
        onPressed: null,
        child: Text('等待验证',
            style: TextStyle(color: theme.colorScheme.primary)),
      );
    }
    return FilledButton(
      onPressed: () => vm.addFriend(uid),
      style: FilledButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        minimumSize: const Size(0, 32),
      ),
      child: const Text('添加'),
    );
  }
}
