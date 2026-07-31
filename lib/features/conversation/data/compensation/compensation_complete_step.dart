import 'package:nebula_flutter/core/services/grpc/compensation/compensation_step.dart';
import 'package:nebula_flutter/core/services/grpc/compensate_state.dart';
import 'package:nebula_flutter/features/conversation/providers/conversation_list_provider.dart';

/// 步骤 5：收尾通知。
///
/// **消费**：`ctx.errors`（所有步骤的错误汇总）+ `ctx.startedAt`。
///
/// 通过 `ConversationListNotifier.onCompensationComplete` 下发 [CompensateState]
/// 到 UI / Drift。部分步骤失败不中断收尾。
class CompensationCompleteStep implements CompensationStep {
  const CompensationCompleteStep();

  @override
  String get name => 'compensationComplete';

  @override
  Future<void> execute(CompensationContext ctx) async {
    ctx.container.read(conversationListProvider.notifier).onCompensationComplete(
          CompensateState(
            startedAt: ctx.startedAt,
            errors: ctx.errors,
          ),
        );
  }
}
