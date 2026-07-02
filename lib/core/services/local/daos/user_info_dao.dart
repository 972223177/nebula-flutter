import 'package:drift/drift.dart';
import 'package:nebula_flutter/features/profile/data/models/user_info_model.dart';

import '../database.dart';
import '../tables/user_info_table.dart';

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

  /// 删除
  Future<int> deleteByUid(int uid) {
    return (delete(userInfos)..where((u) => u.uid.equals(uid))).go();
  }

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
