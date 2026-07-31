import 'package:nebula_flutter/core/services/server_clock.dart';
import 'package:nebula_flutter/features/profile/data/models/user_info_model.dart';
import 'package:nebula_flutter/generated/nebula/conversation/conversation.pb.dart';
import 'package:nebula_flutter/generated/nebula/group/group.pb.dart';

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

/// 群成员 Domain Model（Phase 3）。
///
/// 映射服务端 GroupMember proto。
class GroupMemberModel {
  final int uid;
  final String groupId;
  final String username;
  final String? displayName;
  final String? avatarUrl;
  final GroupMemberRole role; // owner / admin / member
  final int joinedAt;

  /// 入库时间戳(毫秒,serverClock.nowMs())— 仅供诊断("此条数据是不是过老"),
  /// UI 不展示。0 表示未持久化(如 RPC 拉回后未写入 db 的中间态)。
  final int updatedAtMs;

  const GroupMemberModel({
    required this.uid,
    required this.groupId,
    required this.username,
    this.displayName,
    this.avatarUrl,
    this.role = GroupMemberRole.MEMBER,
    required this.joinedAt,
    this.updatedAtMs = 0,
  });

  String get display => displayName ?? username;
  bool get isOwner => role == GroupMemberRole.OWNER;

  // ── Proto → Domain ──

  factory GroupMemberModel.fromProto(
    GroupMember m, {
    required String groupId,
    int updatedAtMs = 0,
  }) {
    return GroupMemberModel(
      uid: m.uid.toInt(),
      groupId: groupId,
      username: m.username,
      displayName: m.displayName.isEmpty ? null : m.displayName,
      avatarUrl: m.avatarUrl.isEmpty ? null : m.avatarUrl,
      role: m.role == GroupMemberRole.GROUP_MEMBER_ROLE_UNKNOWN
          ? GroupMemberRole.MEMBER
          : m.role,
      joinedAt: m.joinedAt.toInt(),
      updatedAtMs: updatedAtMs,
    );
  }

  // ── 不可变更新 ──

  /// 不可变更新 displayName/avatarUrl（供 enrichWithUserInfo 内部使用）。
  ///
  /// user_info 表命中时,优先用 user_info 的最新值覆盖 proto 默认值。
  /// 命中条件:`userInfo.updatedAt > 0`(避免 0/未初始化的占位行干扰)。
  /// 未命中时返回原对象(指针相同)以保留引用相等性,便于 widget diff。
  GroupMemberModel _mergeUserInfo(UserInfoModel userInfo) {
    if (userInfo.updatedAt <= 0) return this;
    // 仅在 user_info 行确实"有内容"时覆盖(proto 默认值通常是空字符串或与本地一致)
    final newDisplay = (userInfo.displayName != null && userInfo.displayName!.isNotEmpty)
        ? userInfo.displayName
        : displayName;
    final newAvatar = (userInfo.avatarUrl != null && userInfo.avatarUrl!.isNotEmpty)
        ? userInfo.avatarUrl
        : avatarUrl;
    if (newDisplay == displayName && newAvatar == avatarUrl) return this;
    return GroupMemberModel(
      uid: uid,
      groupId: groupId,
      username: username,
      displayName: newDisplay,
      avatarUrl: newAvatar,
      role: role,
      joinedAt: joinedAt,
      updatedAtMs: updatedAtMs,
    );
  }
}

/// 用 user_info 表的 displayName/avatarUrl 丰富群成员列表（Phase 6 轻量 SSOT）。
///
/// **背景**:
/// - `loadGroup` RPC 拉回的成员元数据来自服务端 GroupMember proto,displayName/avatarUrl
///   是"成员本人设置"的最新值,但服务端可能因缓存返回旧值
/// - `user_info` 表在群成员进 chat 私聊时也会被 upsert(可能比群 pull 更早)
/// - 两个数据源可能短暂不一致:哪个新用哪个
///
/// **合并规则**:
/// - 仅当 `user_info.updatedAt > 0` 时才参与合并(0 = 未初始化占位)
/// - 优先 user_info 的 displayName(非空时),否则保留 proto 原值
/// - 优先 user_info 的 avatarUrl(非空时),否则保留 proto 原值
/// - 命中但字段与原值相同 → 返回原对象(指针相等,widget diff 友好)
///
/// **未来 Phase 7+**:
/// - 完整 SSOT 化后,此函数改名为 `enrichWithUserInfo` 即可,逻辑不变
/// - 此时 `GroupState.members` 仍来自 Drift 订阅,user_info 仍是补充来源
Future<List<GroupMemberModel>> enrichMembersWithUserInfo(
  List<GroupMemberModel> members,
  Future<UserInfoModel?> Function(int uid) findByUid,
) async {
  final result = <GroupMemberModel>[];
  for (final m in members) {
    final info = await findByUid(m.uid);
    if (info == null) {
      result.add(m);
    } else {
      result.add(m._mergeUserInfo(info));
    }
  }
  return result;
}
