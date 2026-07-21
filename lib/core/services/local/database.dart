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

import 'package:nebula_flutter/generated/nebula/conversation/conversation.pbenum.dart';
import 'package:nebula_flutter/generated/nebula/friend/friend.pbenum.dart';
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
/// - v8:conversations.type 由 text 改为 int,存储 ConversationType 枚举值
///       (PRIVATE=1/GROUP=2,UNKNOWN=0 为哑值),与 proto/SQL DDL 一致。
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
  int get schemaVersion => 8;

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
            // 幂等恢复: 若上次迁移在 INSERT 阶段失败,磁盘会残留
            // friend_requests_old(旧 text 数据)与 friend_requests(新空表),
            // 且 user_version 未推进。下次启动会再次进入本分支,直接
            // ALTER ... RENAME TO friend_requests_old 会因表已存在而失败 → 卡死。
            // 故先检测并还原到"仅原始 friend_requests"状态再重跑。
            if ((await customSelect(
              "SELECT name FROM sqlite_master "
              "WHERE type = 'table' AND name = 'friend_requests_old'",
            ).get())
                .isNotEmpty) {
              await customStatement('DROP TABLE IF EXISTS friend_requests');
              await customStatement(
                'ALTER TABLE friend_requests_old RENAME TO friend_requests',
              );
            }
            await customStatement(
              'ALTER TABLE friend_requests RENAME TO friend_requests_old',
            );
            // rename 会把旧索引 idx_req_to_status_created 一并带到
            // friend_requests_old,导致下方 createTable 的 CREATE INDEX IF NOT EXISTS
            // 因同名已存在而跳过,最终 DROP 旧表时一并删除 → 新表丢失索引。
            // 先清掉指向旧表的残留索引,让 createTable 能重新建索引。
            // 用 IF EXISTS: 部分失败恢复场景下该索引可能已被上次失败的
            // DROP INDEX 删除,此时应为 no-op 而非报错。
            await customStatement(
              'DROP INDEX IF EXISTS idx_req_to_status_created',
            );
            await m.createTable(friendRequests);
            // createTable 只建表不建索引(见 MigrationStrategy.createTable),
            // 需显式重建刚被 DROP 的旧索引,否则新表丢失该索引。
            await customStatement(
              'CREATE INDEX idx_req_to_status_created '
              'ON friend_requests (to_uid, status, created_at)',
            );
            await customStatement('''
              INSERT INTO friend_requests
                (request_id, from_uid, to_uid, message, status,
                 from_username, from_avatar, created_at)
              SELECT
                request_id, from_uid, to_uid, message,
                CASE status
                  WHEN 'accepted' THEN 1
                  WHEN 'ACCEPTED' THEN 1
                  WHEN 'rejected' THEN 2
                  WHEN 'REJECTED' THEN 2
                  ELSE 0
                END,
                from_username, from_avatar, created_at
              FROM friend_requests_old
            ''');
            await customStatement('DROP TABLE friend_requests_old');
          }
          // v8: conversations.type 由 text 改为 int(存 ConversationType 枚举值)。
          // 旧字符串 'group' → 2(GROUP),其余('single'/'private'/空)→ 1(PRIVATE)。
          if (from < 8) {
            // 幂等恢复: 同 v7,防御上次迁移在 INSERT 阶段失败后磁盘残留
            // conversations_old 与新空 conversations 导致的"表已存在"卡死。
            if ((await customSelect(
              "SELECT name FROM sqlite_master "
              "WHERE type = 'table' AND name = 'conversations_old'",
            ).get())
                .isNotEmpty) {
              await customStatement('DROP TABLE IF EXISTS conversations');
              await customStatement(
                'ALTER TABLE conversations_old RENAME TO conversations',
              );
            }
            await customStatement(
              'ALTER TABLE conversations RENAME TO conversations_old',
            );
            // rename 会把旧索引 idx_conv_user_updated 一并带到 conversations_old,
            // 导致下方 createTable 的 CREATE INDEX IF NOT EXISTS 因同名已存在而跳过,
            // 最终 DROP 旧表时一并删除 → 新表丢失索引。先清掉残留索引。
            // 用 IF EXISTS: 部分失败恢复场景下该索引可能已被上次失败的
            // DROP INDEX 删除,此时应为 no-op 而非报错。
            await customStatement(
              'DROP INDEX IF EXISTS idx_conv_user_updated',
            );
            await m.createTable(conversations);
            // createTable 只建表不建索引,需显式重建刚被 DROP 的旧索引,
            // 否则新表丢失 idx_conv_user_updated 索引。
            await customStatement(
              'CREATE INDEX idx_conv_user_updated '
              'ON conversations (user_id, last_updated_at)',
            );
            await customStatement('''
              INSERT INTO conversations
                (conversation_id, user_id, type, name, avatar_url,
                 last_message_preview, last_message_ts, last_updated_at,
                 unread_count, last_read_msg_id)
              SELECT
                conversation_id, user_id,
                CASE type
                  WHEN 'group' THEN 2
                  ELSE 1
                END,
                name, avatar_url,
                last_message_preview, last_message_ts, last_updated_at,
                unread_count, last_read_msg_id
              FROM conversations_old
            ''');
            await customStatement('DROP TABLE conversations_old');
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
