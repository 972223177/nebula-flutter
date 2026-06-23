import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/widgets/top_notification.dart';
import '../providers/group_notifier.dart';
import 'user_search_delegate.dart';

/// 创建群聊页面（Phase 3）。
///
/// 步骤 1:搜索/选择好友 → 步骤 2:输入群名 → 步骤 3:创建。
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
      TopNotification.showError(context, '请输入群名称');
      return;
    }
    if (_selectedUids.isEmpty) {
      TopNotification.showError(context, '请选择好友');
      return;
    }

    final resp = await ref
        .read(groupNotifierProvider.notifier)
        .createGroup(name, _selectedUids.toList());
    if (resp != null && mounted) {
      // 创建成功 → 跳转到新群聊
      context.go('/chat/${resp.conversationId}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(groupNotifierProvider);

    ref.listen(groupNotifierProvider, (prev, next) {
      if (next is GroupError && prev is! GroupError) {
        TopNotification.showError(context, next.message);
      }
    });

    return Scaffold(
      appBar: AppBar(
        title: const Text('创建群聊'),
        actions: [
          TextButton(
            onPressed: state is GroupLoading ? null : _create,
            child: state is GroupLoading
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
