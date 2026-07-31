import 'package:drift/drift.dart';

/// 群成员表 — Drift 表定义(Phase 7 群信息完整 SSOT)
///
/// **设计动机**:
/// - 历史:group_notifier 持有 `GroupState.members` 内存副本(RPC 拉取后塞入),
///   push 事件时直接修改内存 List(违反 SSOT,断连/重连/多页签会出现副本与 db 不一致)
/// - Phase 7:群成员列表的唯一真相源改为本表,UI 通过 [GroupMembersDao.watchByGroup]
///   订阅,所有变更走 `upsert` / `deleteByGroupAndUid`
///
/// **字段对齐**:
/// - 服务端 `GroupMember` proto(uid/username/displayName/avatarUrl/role/joinedAt)
/// - 群 ID 复用 `conversations.conversationId`(群 type=ConversationType.GROUP 的会话),不另建
///   `groups` 元数据表 — group 元数据(name/avatarUrl) 已在 `conversations` 表
///   SSOT 化([ConversationsDao.watchGroups])
///
/// **主键**:`(groupId, uid)` 复合主键,一个用户在某群只有一条记录
///
/// **索引**:`(groupId)` — 命中"按群查成员"主查询路径
///
/// **与 user_info 表的关系**:
/// - 本表存"群成员关系 + 服务端拉取的成员元数据"
/// - `user_info` 表存"用户元数据缓存(uid→displayName/avatarUrl)"
/// - 两条路径都会写,UI 渲染时按 SSOT 走本表(本表是该群最新一次 RPC 的快照)
@DataClassName('GroupMember')
@TableIndex(name: 'idx_gm_group', columns: {#groupId})
class GroupMembers extends Table {
  @override
  String get tableName => 'group_members';

  @override
  Set<Column> get primaryKey => {groupId, uid};

  /// 群 ID(对应 conversations.conversationId,type=ConversationType.GROUP)
  TextColumn get groupId => text().withLength(min: 1, max: 128)();

  /// 成员 uid
  IntColumn get uid => integer()();

  /// 登录名
  TextColumn get username => text().withLength(max: 64).nullable()();

  /// 展示名(可能为空,UI 渲染时回退 username)
  TextColumn get displayName => text().withLength(max: 100).nullable()();

  /// 头像 URL
  TextColumn get avatarUrl => text().withLength(max: 512).nullable()();

  /// 角色:`GroupMemberRole` 枚举(owner/admin/member),存储枚举 `.value`
  /// 默认值 3=GroupMemberRole.MEMBER(写入由 DAO 显式提供,此处仅兜底)
  IntColumn get role =>
      integer().withDefault(const Constant(3))();

  /// 入群时间(毫秒)
  IntColumn get joinedAt => integer()();

  /// 入库时间戳(毫秒,serverClock.nowMs()),用于诊断"成员列表是不是过老"
  IntColumn get updatedAt => integer()();
}
