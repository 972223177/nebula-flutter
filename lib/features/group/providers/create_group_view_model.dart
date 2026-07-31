import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/services/grpc/cancel_scope.dart';
import 'package:nebula_flutter/core/services/local/database_provider.dart';
import 'package:nebula_flutter/core/services/server_clock.dart';
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart';
import 'package:nebula_flutter/features/conversation/data/models/conversation_model.dart';
import 'package:nebula_flutter/generated/nebula/conversation/conversation.pbenum.dart';
import 'package:nebula_flutter/features/group/providers/group_notifier.dart';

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

class CreateGroupPageSuccess extends CreateGroupPageState {
  final String conversationId;
  const CreateGroupPageSuccess(this.conversationId);
}

// ==========================================================================
// CreateGroupPageNotifier — ViewModel（autoDispose）
// ==========================================================================
//
// 内部 ref.listen groupNotifierProvider 捕获全局 Error → 转为页面 Error。
// Widget 只接触 ViewModel。
class CreateGroupPageNotifier extends Notifier<CreateGroupPageState>
    with CancelScope<CreateGroupPageState> {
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
  /// 同时把新群组 upsert 到 Drift（type=ConversationType.GROUP），
  /// 触发 [userGroupsProvider] 的 watchGroups Stream 自动推送新群到"我的群组"列表。
  Future<String?> create(String name, List<int> memberUids) =>
      withCancelOrNull((token) async {
        state = const CreateGroupPageCreating();
        try {
          final resp = await ref
              .read(groupNotifierProvider.notifier)
              .createGroup(name, memberUids, cancelToken: token);
          if (resp == null) {
            // createGroup 内部已设 GroupError，由 ref.listen 转发
            return null;
          }

          // 把新群组 upsert 到本地 Drift
          // → 触发 watchGroups Stream → "我的群组"页自动刷新
          final userId = ref.read(tokenManagerProvider).getCurrentUserId() ?? 0;
          final dao = ref.read(conversationsDaoProvider);
          await dao.upsert(
            ConversationModel(
              conversationId: resp.conversationId,
              userId: userId,
              type: ConversationType.GROUP,
              name: resp.name.isNotEmpty ? resp.name : null,
              lastUpdatedAt: serverClock.nowMs(),
            ),
          );

          state = CreateGroupPageSuccess(resp.conversationId);
          return resp.conversationId;
        } catch (e) {
          state = CreateGroupPageError('$e');
          return null;
        }
      });
}

final createGroupViewModelProvider =
    NotifierProvider.autoDispose<CreateGroupPageNotifier, CreateGroupPageState>(
      CreateGroupPageNotifier.new,
    );
