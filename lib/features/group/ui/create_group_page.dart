import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:nebula_flutter/core/constants/route_paths.dart';
import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/widgets/empty_state.dart';
import 'package:nebula_flutter/core/widgets/nebula_avatar.dart';
import 'package:nebula_flutter/core/widgets/nebula_scaffold.dart';
import 'package:nebula_flutter/core/widgets/shimmer_list.dart';
import 'package:nebula_flutter/core/widgets/top_notification.dart';
import 'package:nebula_flutter/features/contact/providers/contact_list_view_model.dart';
import 'package:nebula_flutter/features/contact/ui/contact_select_list.dart';
import 'package:nebula_flutter/features/group/providers/create_group_view_model.dart';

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
    await vm.create(name, _selectedUids.toList());
    // 跳转逻辑移至 ref.listen(CreateGroupPageSuccess) 中处理，
    // 确保 errorMessage 等副作用在同一处统一管理。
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
      } else if (next is CreateGroupPageSuccess &&
          prev is! CreateGroupPageSuccess) {
        // 群组已 upsert 到 Drift → 上一页（群组列表/会话列表）的 Stream
        // 已自动收到推送并刷新。直达新群会话（断层 B 闭环）：用 pushReplacement
        // 把创建页替换为新群会话，栈顶落在新群聊，无需手动找群。
        TopNotification.showSuccessCtx(context, '群组已创建');
        context.pushReplacement(
          '${RoutePaths.conversations}/${next.conversationId}',
        );
      }
    });

    final isCreating = createState is CreateGroupPageCreating;

    return NebulaScaffold(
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
            padding: const EdgeInsets.all(AppSpacing.lg),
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
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
              child: Text(
                '已选择 ${_selectedUids.length} 位好友',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
            ),
          AppSpacing.gapXs,
          // 软分组（plan 极光主题 C）："已选择 X" 提示与好友列表之间用
          // [AppSpacing.gapSm] 替代原 [NebulaDivider.fullWidth] 硬分割线。
          AppSpacing.gapSm,
          // 好友列表
          Expanded(
            child: switch (contactState) {
              ContactListPageLoading() => ShimmerList(
                itemCount: 8,
                builder: (_) => ListTile(
                  dense: true,
                  leading: NebulaAvatar(
                    radius: 18,
                    glowOpacity: 0,
                    backgroundColor: Theme.of(
                      context,
                    ).colorScheme.surfaceContainerHighest,
                  ),
                  title: Container(
                    width: 100,
                    height: 12,
                    color: Theme.of(
                      context,
                    ).colorScheme.surfaceContainerHighest,
                  ),
                ),
              ),
              ContactListPageError(:final message) => EmptyState(
                icon: Icons.error_outline,
                message: message,
              ),
              ContactListPageReady(:final groupedFriends) => ContactSelectList(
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
