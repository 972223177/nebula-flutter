import 'package:nebula_flutter/core/constants/api_methods.dart';
import 'package:nebula_flutter/core/services/grpc/compensation/compensation_step.dart';
import 'package:nebula_flutter/generated/nebula/conversation/conversation.pb.dart';
import 'package:nebula_flutter/features/conversation/providers/conversation_list_provider.dart';

/// 步骤 1：拉取会话列表。
///
/// 经 `ConversationListNotifier.fetchAndWrite` 单一入口（含 inflight 守卫，
/// 与首屏 build 的拉取并发时共享同一 RPC）。失败经 `onError` 记入 errors map。
///
/// **产出**：`ctx['convListResp']`（[ConvListResp]），供步骤 2/4 消费。
class ConversationListStep implements CompensationStep {
  const ConversationListStep();

  @override
  String get name => ApiMethods.conversationList;

  @override
  Future<void> execute(CompensationContext ctx) async {
    final resp = await ctx.container
        .read(conversationListProvider.notifier)
        .fetchAndWrite(
          onError: (m) => ctx.errors[ApiMethods.conversationList] = Exception(m),
        );
    ctx.set('convListResp', resp);
  }
}
