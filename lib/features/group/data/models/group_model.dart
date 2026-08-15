import 'package:nebula_flutter/core/services/server_clock.dart';
import 'package:nebula_flutter/generated/nebula/conversation/conversation.pb.dart';

/// 群聊 Domain Model（Phase 3）。
///
/// ─── 设计决策：群信息 SSOT 分层 ───
///
/// | 数据维度            | SSOT 来源              | 备注                          |
/// |------------------|---------------------|-----------------------------|
/// | 群名称/头像URL/未读  | `conversations` 表   | Drift Stream 订阅，Phase 2 SSOT |
/// | 群成员列表         | **RPC + 内存副本**     | 当前为一次性拉取,Phase 7+ 改造    |
///
/// **当前实现取舍**:
/// - 群元数据(name/avatar)已走 `conversations` 表,见 `group_notifier._getConversationName`
/// - 群成员列表走 `loadGroup` RPC 一次性拉取后塞入 `GroupState.members`,**非 SSOT**
/// - 完整 SSOT 需新增 `groups` + `group_members` 两张表 + Stream 订阅,工作量超出 0.5d
///
/// **轻量补偿（Phase 6）**:
/// - `loadGroup` 拉回成员后,惰性 upsert 到 `user_info` 表(供 chat/contact 跨路径复用)
/// - UI 渲染时用 `enrichWithUserInfo` 用 `user_info` 表的 displayName/avatarUrl
///   覆盖 proto 默认值,实现"成员昵称在群/私聊/好友页一致"
///
/// **Phase 7+ 计划**:
/// - 新建 `groups` 表(存 name/avatarUrl/ownerUid/createdAt/memberCount,SSOT)
/// - 新建 `group_members` 表(uid+role+joinedAt,SSOT)
/// - 移除 GroupState.members 内存副本,改 Drift Stream 订阅
/// - 此时 `enrichWithUserInfo` 仍保留,作为 user_info 跨路径融合点
///
/// 2026-08-15：`GroupMemberModel` 及 `enrichMembersWithUserInfo` 已拆出下沉至
/// `core/models/group_member_model.dart`（core 数据层引用）；本文件仅保留
/// `GroupModel`（core 零引用，纯 feature 自用）。
class GroupModel {
  final String groupId;
  final String name;
  final String? avatarUrl;
  final int memberCount;
  final int ownerUid;
  final int createdAt;

  const GroupModel({
    required this.groupId,
    required this.name,
    this.avatarUrl,
    this.memberCount = 0,
    required this.ownerUid,
    required this.createdAt,
  });

  // ── Proto → Domain ──

  /// 从 CreateGroupResp 创建。
  factory GroupModel.fromCreate(CreateGroupResp resp, int ownerUid) {
    return GroupModel(
      groupId: resp.conversationId,
      name: resp.name,
      ownerUid: ownerUid,
      createdAt: serverClock.nowMs(),
    );
  }

  // ── 不可变更新 ──

  GroupModel copyWith({
    String? name,
    String? avatarUrl,
    int? memberCount,
    int? ownerUid,
  }) {
    return GroupModel(
      groupId: groupId,
      name: name ?? this.name,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      memberCount: memberCount ?? this.memberCount,
      ownerUid: ownerUid ?? this.ownerUid,
      createdAt: createdAt,
    );
  }
}
