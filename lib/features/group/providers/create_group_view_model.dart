import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/grpc/cancel_scope.dart';
import '../providers/group_notifier.dart';

// ==========================================================================
// 创建群聊页状态
// ==========================================================================

sealed class CreateGroupPageState {
  const CreateGroupPageState();
}

class CreateGroupPageIdle extends CreateGroupPageState {
  const CreateGroupPageIdle();
}

class CreateGroupPageCreating extends CreateGroupPageState {
  const CreateGroupPageCreating();
}

class CreateGroupPageError extends CreateGroupPageState {
  final String message;
  const CreateGroupPageError(this.message);
}

// ==========================================================================
// CreateGroupPageNotifier — ViewModel（autoDispose）
// ==========================================================================
//
// 内部 ref.listen groupNotifierProvider 捕获全局 Error → 转为页面 Error。
// Widget 只接触 ViewModel。
class CreateGroupPageNotifier extends Notifier<CreateGroupPageState> with CancelScope<CreateGroupPageState> {
  @override
  CreateGroupPageState scopedBuild() {
    // 监听全局 GroupNotifier 错误 → 转发为页面 state
    ref.listen<GroupState>(groupNotifierProvider, (prev, next) {
      if (next is GroupError && prev is! GroupError) {
        state = CreateGroupPageError(next.message);
      }
    });

    return const CreateGroupPageIdle();
  }

  /// 创建群聊。
  ///
  /// 成功时返回 convoId 供 Widget 跳转。
  Future<String?> create(String name, List<int> memberUids) async {
    state = const CreateGroupPageCreating();
    final resp = await ref
        .read(groupNotifierProvider.notifier)
        .createGroup(name, memberUids);
    if (resp != null) {
      state = const CreateGroupPageIdle();
      return resp.conversationId;
    }
    // createGroup 内部已设 GroupError，由 ref.listen 转发
    return null;
  }
}

final createGroupViewModelProvider =
    NotifierProvider.autoDispose<CreateGroupPageNotifier,
        CreateGroupPageState>(CreateGroupPageNotifier.new);
