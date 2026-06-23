import 'package:drift/drift.dart';

/// 用户信息表（Phase 6）。
///
/// 只存当前登录用户信息，通过 Drift Stream 同步更新依赖的 UI 组件。
@DataClassName('UserInfo')
class UserInfos extends Table {
  IntColumn get uid => integer()(); // PK
  TextColumn get username => text().withLength(min: 1, max: 50)();
  TextColumn get displayName => text().withLength(min: 1, max: 100).nullable()();
  TextColumn get avatarUrl => text().nullable()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {uid};
}
