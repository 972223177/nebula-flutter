import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:nebula_flutter/features/chat/data/models/message_model.dart';
import 'package:path_provider/path_provider.dart';

import 'daos/conversations_dao.dart';
import 'daos/friend_requests_dao.dart';
import 'daos/friends_dao.dart';
import 'daos/group_members_dao.dart';
import 'daos/messages_dao.dart';
import 'daos/user_info_dao.dart';
import 'tables/conversations_table.dart';
import 'tables/friend_requests_table.dart';
import 'tables/friends_table.dart';
import 'tables/group_members_table.dart';
import 'tables/messages_table.dart';
import 'tables/user_info_table.dart';

part 'database.g.dart';

part 'fts5_setup.dart';

/// Drift 数据库入口
///
/// 6 张表(Conversations / Messages / Friends / FriendRequests / UserInfos / GroupMembers)
/// 6 个 DAO(ConversationsDao / MessagesDao / FriendsDao / FriendRequestsDao /
///           UserInfoDao / GroupMembersDao)
/// 1 个 FTS5 virtual table(messages_fts,由 Fts5Setup 创建)
///
/// **版本演进**:
/// - v1:初始 4 张表(conversations/messages/friends/friend_requests)
/// - v2:新增 user_info 表
/// - v3:新增 messages_fts(FTS5 全文搜索)
/// - v4:新增 group_members 表(群信息完整 SSOT)
@DriftDatabase(
  tables: [Conversations, Messages, Friends, FriendRequests, UserInfos, GroupMembers],
  daos: [ConversationsDao, MessagesDao, FriendsDao, FriendRequestsDao, UserInfoDao, GroupMembersDao],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor])
      : super(executor ?? _openConnection());

  @override
  int get schemaVersion => 4;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async {
          await m.createAll();
          // v3 新增:FTS5 virtual table + 3 触发器
          await Fts5Setup.create(this);
        },
        onUpgrade: (m, from, to) async {
          if (from < 2) await m.createTable(userInfos);
          if (from < 3) {
            // v3 升级:装 FTS5 + 回填已有 messages
            await Fts5Setup.create(this);
            await Fts5Setup.backfill(this);
          }
          if (from < 4) {
            // v4 升级:新建 group_members 表(Phase 7 群信息完整 SSOT)
            // 不需要数据回填——历史群成员会在用户进入对应群信息页时
            // 由 group_notifier.loadGroup 触发 RPC → groupMembersDao.replaceAll
            // 一次性灌入。
            await m.createTable(groupMembers);
            await customStatement(
              'CREATE INDEX IF NOT EXISTS idx_gm_group ON group_members(group_id)',
            );
          }
        },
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

  /// 触发 lazy 连接 + WAL 模式 + warm-up
  ///
  /// 在 app_init 启动期调用一次,提前打开 DB 文件,避免首次访问卡顿。
  /// WAL 模式提升写入性能 + 崩溃恢复安全性（IM 高频写入场景必需）。
  Future<void> open() async {
    await customStatement('PRAGMA journal_mode = WAL;');
    await select(conversations).get();
  }
}
