import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/widgets/shimmer_list.dart';
import '../../../core/widgets/top_notification.dart';
import '../providers/add_friend_view_model.dart';

/// 添加好友页（纯 UI）。
///
/// 业务逻辑全部走 addFriendViewModelProvider。
/// TextEditingController 保留在 Widget State（UI 生命周期），
/// debounce/search/addFriend 委托给 ViewModel。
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

    // 副作用：搜索/添加失败 → 弹 SnackBar + 添加成功 → 弹提示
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
                          final isSent = state.sentUids.contains(uid);
                          final disabled = isAdding || isSent;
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
                            trailing: TextButton(
                              onPressed: disabled ? null : () => vm.addFriend(uid),
                              child: isAdding
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2),
                                    )
                                  : Text(
                                      isSent ? '已申请' : '添加',
                                      style: TextStyle(
                                        color: isSent
                                            ? theme.colorScheme.outline
                                            : null,
                                      ),
                                    ),
                            ),
                          );
                        },
                      ),
                    ),
          },
        ],
      ),
    );
  }
}
