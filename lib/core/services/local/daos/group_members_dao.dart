import 'package:drift/drift.dart';

import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/core/services/local/tables/group_members_table.dart';
import 'package:nebula_flutter/features/group/data/models/group_model.dart';
import 'package:nebula_flutter/generated/nebula/conversation/conversation.pb.dart';
import 'package:nebula_flutter/generated/nebula/group/group.pbenum.dart';

part 'group_members_dao.g.dart';

/// 群成员 DAO — Stream watch 是群成员 SSOT 唯一读取入口
///
/// **设计动机**(Phase 7 群信息完整 SSOT):
/// - 历史:group_notifier 持有 `GroupState.members` 内存副本,push 事件直接改 List
/// - Phase 7:成员列表唯一真相源 = 本表;UI 通过 [watchByGroup] 订阅 Stream
/// - RPC push handler / 重连补偿 → 写 `upsert` / `deleteByGroupAndUid` / `replaceFromProto`
///
/// **写入策略**:
/// - [upsert]:单条 PK 冲突覆盖(常用于 push 触发的单成员更新)
/// - [deleteByGroupAndUid]:踢人/退群时按 (groupId, uid) 删
/// - [replaceFromProto]:整组替换(常用于 RPC 拉取后整体刷新;事务内 `deleteByGroup` + `upsertBatch`)
///
/// **Stream 行为**:
/// - [watchByGroup] 持续订阅某群成员,任何 upsert/delete 都触发 UI 重建
/// - UI 永远拿"当前 DB 快照",不存在"内存副本与 db 不一致"问题
@DriftAccessor(tables: [GroupMembers])
class GroupMembersDao extends DatabaseAccessor<AppDatabase>
    with _$GroupMembersDaoMixin {
  GroupMembersDao(super.db);

  /// 订阅指定群的成员列表(按 joinedAt 升序 — 早入群在前,符合群成员常见展示习惯)。
  ///
  /// 命中 `idx_gm_group` 索引的 groupId 前缀。
  Stream<List<GroupMemberModel>> watchByGroup(String groupId) {
    final query = select(groupMembers)
      ..where((g) => g.groupId.equals(groupId))
      ..orderBy([(g) => OrderingTerm.asc(g.joinedAt)]);

    return query.watch().map(
          (rows) => rows.map(_toModel).toList(growable: false),
        );
  }

  /// 按 (groupId, uid) 查询单条成员(测试与补偿场景用)。
  ///
  /// 普通业务路径应使用 [watchByGroup] 订阅,本方法仅供一次性读取。
  /// 返回 null 表示该群没有此成员。
  Future<GroupMemberModel?> findByGroupAndUid(
    String groupId,
    int uid,
  ) async {
    final row = await (select(groupMembers)
          ..where((g) => g.groupId.equals(groupId) & g.uid.equals(uid))
          ..limit(1))
        .getSingleOrNull();
    return row == null ? null : _toModel(row);
  }

  /// 写入或更新(PK 冲突覆盖) — 单条成员 upsert。
  ///
  /// 典型场景:
  /// - `MemberJoinedPayload` push 携带 uids 列表 → 循环 upsert
  /// - `MemberLeftPayload` / `MemberKickedPayload` push 通常走 [deleteByGroupAndUid]
  Future<void> upsert(GroupMemberModel member) {
    return into(groupMembers).insertOnConflictUpdate(_toCompanion(member));
  }

  /// 批量 upsert(RPC 拉取后批量写入,避免 N 次单条 IO)。
  ///
  /// 注意:批量写入不会"先清空再写",调用方需自行保证"如果整组替换"应先调
  /// [deleteByGroup] 再 [upsertBatch]——这是 [replaceFromProto] 的封装。
  Future<void> upsertBatch(List<GroupMemberModel> members) {
    return batch((b) {
      b.insertAll(
        groupMembers,
        members.map(_toCompanion),
        mode: InsertMode.insertOrReplace,
      );
    });
  }

  /// 删除某群某成员(踢人/退群)。
  Future<int> deleteByGroupAndUid(String groupId, int uid) {
    return (delete(groupMembers)
          ..where((g) => g.groupId.equals(groupId) & g.uid.equals(uid)))
        .go();
  }

  /// 清空某群全部成员(解散群/数据修复用,正常业务路径不调)。
  Future<int> deleteByGroup(String groupId) {
    return (delete(groupMembers)..where((g) => g.groupId.equals(groupId))).go();
  }

  /// 从 proto 列表整组替换(便捷封装,供 group_notifier.loadGroup 调用)。
  ///
  /// **事务性**:`deleteByGroup` + `upsertBatch` 包在 transaction 内,Drift Stream
  /// 推送只看到最终态,不会观察到中间"空列表"状态。
  ///
  /// [updatedAtMs]: 写入每行的 updatedAt 字段(通常用 serverClock.nowMs())。
  Future<void> replaceFromProto(
    String groupId,
    GroupMembersResp resp, {
    required int updatedAtMs,
  }) {
    final list = resp.members
        .map((m) => GroupMemberModel.fromProto(
              m,
              groupId: groupId,
              updatedAtMs: updatedAtMs,
            ))
        .toList(growable: false);
    return transaction(() async {
      await deleteByGroup(groupId);
      if (list.isNotEmpty) {
        await upsertBatch(list);
      }
    });
  }

  // ── Drift Row ↔ Domain Model 转换 ──

  GroupMembersCompanion _toCompanion(GroupMemberModel m) {
    return GroupMembersCompanion(
      groupId: Value(m.groupId),
      uid: Value(m.uid),
      username: Value(m.username),
      displayName: Value(m.displayName),
      avatarUrl: Value(m.avatarUrl),
      role: Value(m.role.value),
      joinedAt: Value(m.joinedAt),
      updatedAt: Value(m.updatedAtMs),
    );
  }

  GroupMemberModel _toModel(GroupMember data) {
    return GroupMemberModel(
      uid: data.uid,
      groupId: data.groupId,
      username: data.username ?? '',
      displayName: data.displayName,
      avatarUrl: data.avatarUrl,
      role: GroupMemberRole.valueOf(data.role) ?? GroupMemberRole.MEMBER,
      joinedAt: data.joinedAt,
      updatedAtMs: data.updatedAt,
    );
  }
}
