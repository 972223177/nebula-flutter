import 'package:nebula_flutter/core/services/server_clock.dart';
import 'package:nebula_flutter/generated/nebula/conversation/conversation.pb.dart';
import 'package:nebula_flutter/generated/nebula/group/group.pb.dart';

/// 群聊 Domain Model（Phase 3）。
///
/// 群聊元数据在 conversations 表中管理（type='group'），
/// 本 Model 用于群信息页展示（纯内存，不建 Drift 表）。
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
  }) {
    return GroupModel(
      groupId: groupId,
      name: name ?? this.name,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      memberCount: memberCount ?? this.memberCount,
      ownerUid: ownerUid,
      createdAt: createdAt,
    );
  }
}

/// 群成员 Domain Model（Phase 3）。
///
/// 映射服务端 GroupMember proto。
class GroupMemberModel {
  final int uid;
  final String username;
  final String? displayName;
  final String? avatarUrl;
  final String role; // owner / admin / member
  final int joinedAt;

  const GroupMemberModel({
    required this.uid,
    required this.username,
    this.displayName,
    this.avatarUrl,
    this.role = 'member',
    required this.joinedAt,
  });

  String get display => displayName ?? username;
  bool get isOwner => role == 'owner';

  // ── Proto → Domain ──

  factory GroupMemberModel.fromProto(GroupMember m) {
    return GroupMemberModel(
      uid: m.uid.toInt(),
      username: m.username,
      displayName: m.displayName.isEmpty ? null : m.displayName,
      avatarUrl: m.avatarUrl.isEmpty ? null : m.avatarUrl,
      role: m.role.isEmpty ? 'member' : m.role,
      joinedAt: m.joinedAt.toInt(),
    );
  }
}
