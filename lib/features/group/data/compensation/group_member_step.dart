import 'package:nebula_flutter/core/services/grpc/compensation/compensation_step.dart';
import 'package:nebula_flutter/core/services/grpc/connection_config.dart';
import 'package:nebula_flutter/core/utils/nebula_logger.dart';
import 'package:nebula_flutter/generated/nebula/conversation/conversation.pb.dart';
import 'package:nebula_flutter/features/conversation/data/repositories/conversation_repository_provider.dart';
import 'package:nebula_flutter/features/group/providers/group_notifier.dart';

/// 步骤 4：对每个群会话补拉群成员。
///
/// **消费**：`ctx['convListResp']`（步骤 1 产出）。
///
/// 并发批处理（`ConnectionConfig.pullConcurrency`），避免长群列表逐个 await 阻塞。
class GroupMemberStep implements CompensationStep {
  const GroupMemberStep();

  static final _log = const NebulaLogger('GroupMemberStep');

  @override
  String get name => 'groupMembers';

  @override
  Future<void> execute(CompensationContext ctx) async {
    final convListResp = ctx.get<ConvListResp>('convListResp');
    if (convListResp == null) return;

    final groupConvs = convListResp.conversations
        .where(
          (c) => c.type == ConversationType.GROUP && c.conversationId.isNotEmpty,
        )
        .toList();

    var i = 0;
    while (i < groupConvs.length) {
      final batch = groupConvs.skip(i).take(ConnectionConfig.pullConcurrency);
      final futures = batch.map((conv) async {
        try {
          final convRepo = ctx.container.read(conversationRepositoryProvider);
          final members = await convRepo
              .groupMembers(conv.conversationId)
              .timeout(ConnectionConfig.stepTimeout);
          ctx.container
              .read(groupNotifierProvider.notifier)
              .onMembersUpdated(conv.conversationId, members);
        } catch (e) {
          _log.error('group=${conv.conversationId} 失败: $e', error: e);
          ctx.errors['group/${conv.conversationId}/members'] = e;
        }
      });
      await Future.wait(futures);
      i += ConnectionConfig.pullConcurrency;
    }
  }
}
