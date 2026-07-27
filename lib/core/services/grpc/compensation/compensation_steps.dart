import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'compensation_step.dart';
import '../../../../features/chat/data/compensation/active_chat_message_step.dart';
import '../../../../features/contact/data/compensation/friend_step.dart';
import '../../../../features/conversation/data/compensation/compensation_complete_step.dart';
import '../../../../features/conversation/data/compensation/conversation_list_step.dart';
import '../../../../features/group/data/compensation/group_member_step.dart';

/// 补偿步骤注册表。
///
/// 新增补偿步骤只需：
/// 1. 实现 [CompensationStep]；
/// 2. 加入此列表。
/// 无需修改 [ReconnectCompensationService]。
///
/// 步骤间数据通过 [CompensationContext] 的 `get/set` 传递：
///
/// | 步骤 | 产出 | 消费 |
/// |------|------|------|
/// | 1 会话列表 | `ctx['convListResp']` | - |
/// | 2 活跃会话消息 | - | `ctx['convListResp']` |
/// | 3 好友 | - | - |
/// | 4 群成员 | - | `ctx['convListResp']` |
/// | 5 收尾通知 | - | `ctx.errors` + `ctx.startedAt` |
final compensationStepsProvider = Provider<List<CompensationStep>>((ref) {
  return const [
    ConversationListStep(),
    ActiveChatMessageStep(),
    FriendStep(),
    GroupMemberStep(),
    CompensationCompleteStep(),
  ];
});
