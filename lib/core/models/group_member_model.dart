import 'package:nebula_flutter/core/models/user_info_model.dart';
import 'package:nebula_flutter/generated/nebula/group/group.pb.dart';

/// 群成员 Domain Model（Phase 3）。
///
/// 2026-08-15 从 `features/group/data/models/group_model.dart` 拆出下沉至 core：
/// 被 core 数据层（[GroupMembersDao]）引用，且依赖已下沉的 [UserInfoModel]；
/// [GroupModel] 仍留在 feature（core 零引用，纯 feature 自用）。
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
