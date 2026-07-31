import 'package:drift/drift.dart';
import 'package:nebula_flutter/features/profile/data/models/user_info_model.dart';

import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/core/services/local/tables/user_info_table.dart';

part 'user_info_dao.g.dart';

/// 用户信息 DAO（Phase 6）。
@DriftAccessor(tables: [UserInfos])
class UserInfoDao extends DatabaseAccessor<AppDatabase>
    with _$UserInfoDaoMixin {
  UserInfoDao(super.db);

  /// 订阅当前用户信息（SSOT 读取入口）
  Stream<UserInfoModel?> watchByUid(int uid) {
    return (select(userInfos)..where((u) => u.uid.equals(uid)))
        .watchSingleOrNull()
        .map((row) => row != null ? _toModel(row) : null);
  }

  /// 按 uid 查询单条用户信息（测试与补偿场景用）。
  ///
  /// 普通业务路径应使用 [watchByUid] 订阅,本方法仅供一次性读取(如群成员
  /// 惰性更新、push 触发的"取对方名字"等不需要持续订阅的场景)。
  /// 返回 null 表示该 uid 不存在(可能从未同步过)。
  Future<UserInfoModel?> findByUid(int uid) async {
    final row = await (select(userInfos)..where((u) => u.uid.equals(uid)))
        .getSingleOrNull();
    return row == null ? null : _toModel(row);
  }

  /// 写入或更新
  Future<void> upsert(UserInfoModel model) {
    return into(userInfos).insertOnConflictUpdate(_toCompanion(model));
  }

  /// 批量 upsert(群成员列表拉取/同步用,避免 N 次单条 IO — 性能项 B4)。
  ///
  /// 在单个事务内一次性写入,语义与 [upsert] 完全一致(只更新 companion 提供的
  /// 列,绝不丢列),仅把 N 次 IO 合并为 1 次。
  Future<void> upsertBatch(List<UserInfoModel> models) {
    return batch((b) {
      b.insertAll(
        userInfos,
        models.map(_toCompanion),
        mode: InsertMode.insertOrReplace,
      );
    });
  }

  /// 仅在行不存在时插入（不覆盖已有数据）。
  ///
  /// **使用场景**:群成员惰性 upsert 路径,本地可能已有"比服务端缓存新"的
  /// displayName/avatarUrl(用户在其他场景如 chat 私聊中拉过),此路径应
  /// 信任本地,只在本地完全没有该 uid 的占位行时才创建。
  ///
  /// **与 [upsert] 的区别**:`upsert` 是 PK 冲突覆盖(用于 auth_repository
  /// 登录/注册自己,本地一定没有或允许覆盖);本方法是"插入语义",用于
  /// "从外部拉来数据补充本地但不应破坏已有数据"的场景。
  ///
  /// 返回 1 = 新插入,0 = 已存在跳过。
  Future<int> upsertIfAbsent(UserInfoModel model) async {
    final existing = await findByUid(model.uid);
    if (existing != null) return 0;
    await upsert(model);
    return 1;
  }

  /// 删除
  Future<int> deleteByUid(int uid) {
    return (delete(userInfos)..where((u) => u.uid.equals(uid))).go();
  }

  /// 清空全部本地用户资料（登出时调用，避免同 uid 重登读到旧缓存）。
  Future<void> clear() => delete(userInfos).go();

  UserInfosCompanion _toCompanion(UserInfoModel m) => UserInfosCompanion(
        uid: Value(m.uid),
        username: Value(m.username),
        displayName: Value(m.displayName),
        avatarUrl: Value(m.avatarUrl),
        updatedAt: Value(m.updatedAt),
      );

  UserInfoModel _toModel(UserInfo row) => UserInfoModel(
        uid: row.uid,
        username: row.username,
        displayName: row.displayName,
        avatarUrl: row.avatarUrl,
        updatedAt: row.updatedAt,
      );
}
