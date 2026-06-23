import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:nebula_flutter/features/chat/data/models/message_model.dart';
import 'package:path_provider/path_provider.dart';

import 'daos/conversations_dao.dart';
import 'daos/friend_requests_dao.dart';
import 'daos/friends_dao.dart';
import 'daos/messages_dao.dart';
import 'daos/user_info_dao.dart';
import 'tables/conversations_table.dart';
import 'tables/friend_requests_table.dart';
import 'tables/friends_table.dart';
import 'tables/messages_table.dart';
import 'tables/user_info_table.dart';

part 'database.g.dart';

/// Drift 数据库入口
///
/// 4 张表(Conversations / Messages / Friends / FriendRequests)
/// 4 个 DAO(ConversationsDao / MessagesDao / FriendsDao / FriendRequestsDao)
///
/// 跨端配置:用 [driftDatabase] 官方工厂一行封装:
///   - macOS / iOS / Android:NativeDatabase.createInBackground + getApplicationSupportDirectory
///   - Android tmp 目录 OOM:drift_flutter 自动处理 sqlite3.tempDirectory
///   - 不需要 sqlite3_flutter_libs(drift 2.32+ 自带 native lib)
///   - Web 暂不支持(需 WasmDatabase + worker 脚本,Phase 4+ 再考虑)
///
/// 编译模式:tables/daos 是普通 Dart 文件(import drift),drift 生成的代码
/// 通过 `part 'database.g.dart';` 把 _$AppDatabase 等混入 database.dart。
@DriftDatabase(
  tables: [Conversations, Messages, Friends, FriendRequests, UserInfos],
  daos: [ConversationsDao, MessagesDao, FriendsDao, FriendRequestsDao, UserInfoDao],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor])
      : super(executor ?? _openConnection());

  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) => m.createAll(),
        onUpgrade: (m, from, to) async {
          if (from < 2) await m.createTable(userInfos);
        },
        // 后续 Phase 3+ 升级时:
        // onUpgrade: (m, from, to) async { ... }
      );

  static QueryExecutor _openConnection() {
    return driftDatabase(
      name: 'nebula',
      native: const DriftNativeOptions(
        databaseDirectory: getApplicationSupportDirectory,
      ),
    );
  }

  /// 测试构造函数 — 注入 in-memory SQLite
  ///
  /// ```dart
  /// final db = AppDatabase.forTesting(NativeDatabase.memory());
  /// ```
  AppDatabase.forTesting(super.executor);

  /// 触发 lazy 连接 + warm-up
  ///
  /// 在 app_init 启动期调用一次,提前打开 DB 文件,避免首次访问卡顿
  Future<void> open() async {
    await select(conversations).get();
  }
}
