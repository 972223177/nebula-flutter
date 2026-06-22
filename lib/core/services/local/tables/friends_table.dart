import 'package:drift/drift.dart';

/// 好友表 — Drift 表定义
///
/// 字段对齐 [FriendModel](lib/features/contact/data/models/friend_model.dart)
/// 复合主键 (user_id, uid) — 一个用户对应一个好友表
/// user_id 支持多用户隔离(原 Hive 靠 Box 名)
@DataClassName('Friend')
@TableIndex(name: 'idx_friend_user_pinyin', columns: {#userId, #pinyin})
class Friends extends Table {
  @override
  String get tableName => 'friends';

  @override
  Set<Column> get primaryKey => {userId, uid};

  TextColumn get userId => text().withLength(min: 1, max: 32)();
  IntColumn get uid => integer()();
  TextColumn get username => text().withLength(max: 64).nullable()();
  TextColumn get displayName => text().withLength(max: 64).nullable()();
  TextColumn get avatarUrl => text().withLength(max: 512).nullable()();
  TextColumn get remark => text().withLength(max: 128).nullable()();
  TextColumn get status =>
      text().withLength(min: 1, max: 16).withDefault(const Constant('active'))();
  TextColumn get pinyin => text().withLength(max: 256).nullable()();
  IntColumn get createdAt => integer().nullable()();
}
