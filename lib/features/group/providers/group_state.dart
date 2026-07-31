import 'package:nebula_flutter/features/group/data/models/group_model.dart';

// ==========================================================================
// State — Phase 7 群信息完整 SSOT 改造
// ==========================================================================
//
// 设计决策:
// - 群元数据(GroupModel): 仍由 `conversations` 表 SSOT 化(已存在,Phase 2 SSOT),
//   group_notifier 持有 group 摘要(用于 push 事件触发的本地状态更新,如
//   GROUP_UPDATED 改 name、GROUP_DISSOLVED 清空)。
// - 群成员列表: **不再** 在 `GroupState` 中持有副本,改由 UI 通过
//   [groupMembersDaoProvider].watchByGroup(groupId) 直接订阅 Drift stream
//   (DAO 边界即 SSOT 边界)。
// - 这消除了"group_notifier.members 与 group_members db 行不一致"的所有路径
//   (push 事件/RPC 拉取/重连补偿都直接写 db,UI 自然反映)。
//
// 旧 `GroupState.members` 字段已删除 — UI 端应:
// 1. `ref.watch(groupNotifierProvider)` 拿群元数据(`groupId`)
// 2. `ref.watch(groupMembersDaoProvider).watchByGroup(groupId)` 拿成员
// 3. 两者 sealed state 合并由 GroupInfoPageNotifier 处理

sealed class GroupState {
  const GroupState();
}

class GroupInitial extends GroupState {
  const GroupInitial();
}

class GroupLoading extends GroupState {
  const GroupLoading();
}

/// 群已加载(元数据已就绪,成员由 UI 侧通过 [groupMembersDaoProvider] 订阅)。
class GroupLoaded extends GroupState {
  final GroupModel group;
  final int currentUserId;

  const GroupLoaded({
    required this.group,
    this.currentUserId = 0,
  });
}

class GroupError extends GroupState {
  final String message;
  const GroupError({required this.message});
}
