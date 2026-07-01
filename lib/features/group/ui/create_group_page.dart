import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/route_paths.dart';
import '../../../../core/widgets/empty_state.dart';
import '../../../../core/widgets/shimmer_list.dart';
import '../../../../core/widgets/top_notification.dart';
import '../../contact/providers/contact_list_view_model.dart';
import '../../contact/ui/contact_select_list.dart';
import '../providers/create_group_view_model.dart';

/// 创建群聊页面。
///
/// 显示 DB 中全部好友（字母分组），M3 Checkbox 多选 → 创建群聊。
class CreateGroupPage extends ConsumerStatefulWidget {
  const CreateGroupPage({super.key});

  @override
  ConsumerState<CreateGroupPage> createState() => _CreateGroupPageState();
}

class _CreateGroupPageState extends ConsumerState<CreateGroupPage> {
  final _nameController = TextEditingController();
  final _selectedUids = <int>{};

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _toggle(int uid) {
    setState(() {
      if (_selectedUids.contains(uid)) {
        _selectedUids.remove(uid);
      } else {
        _selectedUids.add(uid);
      }
    });
  }

  Future<void> _create() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      TopNotification.showError('请输入群名称');
      return;
    }
    if (_selectedUids.isEmpty) {
      TopNotification.showError('请选择好友');
      return;
    }

    final vm = ref.read(createGroupViewModelProvider.notifier);
    final convId = await vm.create(name, _selectedUids.toList());
    if (convId != null && mounted) {
      context.go('${RoutePaths.conversations}/$convId');
    }
  }

  @override
  Widget build(BuildContext context) {
    final createState = ref.watch(createGroupViewModelProvider);
    final contactState = ref.watch(contactListPageViewModelProvider);

    ref.listen<CreateGroupPageState>(createGroupViewModelProvider, (
      prev,
      next,
    ) {
      if (next is CreateGroupPageError && prev is! CreateGroupPageError) {
        TopNotification.showErrorCtx(context, next.message);
      }
    });

    final isCreating = createState is CreateGroupPageCreating;

    return Scaffold(
      appBar: AppBar(
        title: const Text('创建群聊'),
        actions: [
          TextButton(
            onPressed: isCreating ? null : _create,
            child: isCreating
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(
                    _selectedUids.isNotEmpty
                        ? '创建(${_selectedUids.length})'
                        : '创建',
                  ),
          ),
        ],
      ),
      body: Column(
        children: [
          // 群名称
          Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              controller: _nameController,
              decoration: const InputDecoration(
                labelText: '群名称',
                hintText: '请输入群聊名称',
                border: OutlineInputBorder(),
              ),
            ),
          ),
          // 选择提示
          if (_selectedUids.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                '已选择 ${_selectedUids.length} 位好友',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.primary,
                    ),
              ),
            ),
          const SizedBox(height: 4),
          const Divider(height: 1),
          // 好友列表
          Expanded(
            child: switch (contactState) {
              ContactListPageLoading() => ShimmerList(
                  itemCount: 8,
                  builder: (_) => ListTile(
                    dense: true,
                    leading: CircleAvatar(
                      radius: 18,
                      backgroundColor:
                          Theme.of(context).colorScheme.surfaceContainerHighest,
                    ),
                    title: Container(
                      width: 100,
                      height: 12,
                      color: Theme.of(context)
                          .colorScheme
                          .surfaceContainerHighest,
                    ),
                  ),
                ),
              ContactListPageError(:final message) => EmptyState(
                  icon: Icons.error_outline,
                  message: message,
                ),
              ContactListPageReady(:final groupedFriends) =>
                ContactSelectList(
                  groupedFriends: groupedFriends,
                  selectedUids: _selectedUids,
                  onToggle: _toggle,
                ),
            },
          ),
        ],
      ),
    );
  }
}
