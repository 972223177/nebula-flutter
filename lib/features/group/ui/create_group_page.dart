import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/widgets/top_notification.dart';
import '../providers/create_group_view_model.dart';
import 'user_search_delegate.dart';

/// 创建群聊页面（纯 UI + 搜索选择交互）。
///
/// 创建逻辑在 ViewModel，selectedUids 保留在 Widget（搜索选择是 UI 交互态）。
class CreateGroupPage extends ConsumerStatefulWidget {
  const CreateGroupPage({super.key});

  @override
  ConsumerState<CreateGroupPage> createState() => _CreateGroupPageState();
}

class _CreateGroupPageState extends ConsumerState<CreateGroupPage> {
  final _nameController = TextEditingController();
  final Set<int> _selectedUids = {};

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _selectFriends() async {
    final uids = await showSearch<Set<int>>(
      context: context,
      delegate: UserSearchDelegate(),
    );
    if (uids != null && mounted) {
      setState(() {
        _selectedUids.clear();
        _selectedUids.addAll(uids);
      });
    }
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
    final convoId = await vm.create(name, _selectedUids.toList());
    if (convoId != null && mounted) {
      context.go('/chat/$convoId');
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(createGroupViewModelProvider);

    // 副作用：创建失败 → 弹 SnackBar
    ref.listen<CreateGroupPageState>(createGroupViewModelProvider, (
      prev,
      next,
    ) {
      if (next is CreateGroupPageError && prev is! CreateGroupPageError) {
        TopNotification.showErrorCtx(context, next.message);
      }
    });

    final isCreating = state is CreateGroupPageCreating;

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
                : const Text('创建'),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _nameController,
              decoration: const InputDecoration(
                labelText: '群名称',
                hintText: '请输入群聊名称',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            ListTile(
              leading: const Icon(Icons.person_add),
              title: Text(
                _selectedUids.isNotEmpty
                    ? '已选择 ${_selectedUids.length} 位好友'
                    : '选择好友',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: _selectFriends,
            ),
          ],
        ),
      ),
    );
  }
}
