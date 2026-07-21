import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:nebula_flutter/features/chat/data/models/message_model.dart';
import 'package:path_provider/path_provider.dart';

import 'daos/ai_assistant_messages_dao.dart';
import 'daos/conversations_dao.dart';
import 'daos/friend_requests_dao.dart';
import 'daos/friends_dao.dart';
import 'daos/group_members_dao.dart';
import 'daos/messages_dao.dart';
import 'daos/user_info_dao.dart';
import 'tables/ai_assistant_messages_table.dart';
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
/// 7 张表(Conversations / Messages / Friends / FriendRequests / UserInfos /
///       GroupMembers / AiAssistantMessages)
/// 7 个 DAO(ConversationsDao / MessagesDao / FriendsDao / FriendRequestsDao /
///       UserInfoDao / GroupMembersDao / AiAssistantMessagesDao)
/// 1 个 FTS5 virtual table(messages_fts,由 Fts5Setup 创建)
///
/// **版本演进**:
/// - v1:初始 4 张表(conversations/messages/friends/friend_requests)
/// - v2:新增 user_info 表
/// - v3:新增 messages_fts(FTS5 全文搜索)
/// - v4:新增 group_members 表(群信息完整 SSOT)
/// - v5:tokenize 改为 trigram(中文分词)
/// - v6:新增 ai_assistant_messages 表(AI 助手消息持久化,见 review H1 修复)
/// - v7:friend_requests.status 由 text 改为 int,存储 FriendRequestStatus 枚举值
///       (PENDING=0/ACCEPTED=1/REQUEST_REJECTED=2),与 proto/SQL DDL 一致。
@DriftDatabase(
  tables: [
    Conversations,
    Messages,
    Friends,
    FriendRequests,
    UserInfos,
    GroupMembers,
    AiAssistantMessages,
  ],
  daos: [
    ConversationsDao,
    MessagesDao,
    FriendsDao,
    FriendRequestsDao,
    UserInfoDao,
    GroupMembersDao,
    AiAssistantMessagesDao,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor])
      : super(executor ?? _openConnection());

  @override
  int get schemaVersion => 7;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async {
          await m.createAll();
          await Fts5Setup.create(this);
        },
        onUpgrade: (m, from, to) async {
          if (from < 2) await m.createTable(userInfos);
          if (from < 3) {
            await Fts5Setup.create(this);
            await Fts5Setup.backfill(this);
          }
          if (from < 4) {
            await m.createTable(groupMembers);
            await customStatement(
              'CREATE INDEX IF NOT EXISTS idx_gm_group ON group_members(group_id)',
            );
          }
          if (from < 5) {
            // v5: tokenize 改为 trigram（中文分词），重建 FTS 表 + 回填
            await customStatement('DROP TABLE IF EXISTS messages_fts');
            await Fts5Setup.create(this);
            await Fts5Setup.backfill(this);
          }
          if (from < 6) {
            // v6: 新增 ai_assistant_messages 表（H1 修复)
            await m.createTable(aiAssistantMessages);
          }
          // v7: friend_requests.status 由 text 改为 int(存 FriendRequestStatus 枚举值)。
          if (from < 7) {
            await customStatement(
              'ALTER TABLE friend_requests RENAME TO friend_requests_old',
            );
            await m.createTable(friendRequests);
            await customStatement('''
              INSERT INTO friend_requests
                (requestId, fromUid, toUid, message, status, fromUsername, fromAvatar, createdAt)
              SELECT
                requestId, fromUid, toUid, message,
                CASE status
                  WHEN 'accepted' THEN 1
                  WHEN 'ACCEPTED' THEN 1
                  WHEN 'rejected' THEN 2
                  WHEN 'REJECTED' THEN 2
                  ELSE 0
                END,
                fromUsername, fromAvatar, createdAt
              FROM friend_requests_old
            ''');
            await customStatement('DROP TABLE friend_requests_old');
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
