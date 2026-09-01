import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:nebula_flutter/core/models/message_model.dart';
import 'package:path_provider/path_provider.dart';

import 'package:nebula_flutter/core/services/local/daos/ai_assistant_messages_dao.dart';
import 'package:nebula_flutter/core/services/local/daos/assistant_personas_dao.dart';
import 'package:nebula_flutter/core/services/local/daos/assistant_session_messages_dao.dart';
import 'package:nebula_flutter/core/services/local/daos/assistant_sessions_dao.dart';
import 'package:nebula_flutter/core/services/local/daos/conversations_dao.dart';
import 'package:nebula_flutter/core/services/local/daos/friend_requests_dao.dart';
import 'package:nebula_flutter/core/services/local/daos/friends_dao.dart';
import 'package:nebula_flutter/core/services/local/daos/group_members_dao.dart';
import 'package:nebula_flutter/core/services/local/daos/messages_dao.dart';
import 'package:nebula_flutter/core/services/local/daos/model_integrity_baselines_dao.dart';
import 'package:nebula_flutter/core/services/local/daos/user_info_dao.dart';

import 'package:nebula_flutter/generated/nebula/conversation/conversation.pbenum.dart';
import 'package:nebula_flutter/generated/nebula/friend/friend.pbenum.dart';
import 'package:nebula_flutter/generated/nebula/group/group.pbenum.dart';
import 'package:nebula_flutter/generated/nebula/message_type.pbenum.dart';
import 'package:nebula_flutter/core/services/local/tables/ai_assistant_messages_table.dart';
import 'package:nebula_flutter/core/services/local/tables/assistant_personas_table.dart';
import 'package:nebula_flutter/core/services/local/tables/assistant_session_messages_table.dart';
import 'package:nebula_flutter/core/services/local/tables/assistant_sessions_table.dart';
import 'package:nebula_flutter/core/services/local/tables/conversations_table.dart';
import 'package:nebula_flutter/core/services/local/tables/friend_requests_table.dart';
import 'package:nebula_flutter/core/services/local/tables/friends_table.dart';
import 'package:nebula_flutter/core/services/local/tables/group_members_table.dart';
import 'package:nebula_flutter/core/services/local/tables/messages_table.dart';
import 'package:nebula_flutter/core/services/local/tables/model_integrity_baselines_table.dart';
import 'package:nebula_flutter/core/services/local/tables/user_info_table.dart';

part 'database.g.dart';

part 'fts5_setup.dart';

/// Drift 数据库入口
///
/// 10 张表(Conversations / Messages / Friends / FriendRequests / UserInfos /
///       GroupMembers / AiAssistantMessages / AssistantSessions /
///       AssistantPersonas / AssistantSessionMessages)
/// 10 个 DAO(ConversationsDao / MessagesDao / FriendsDao / FriendRequestsDao /
///       UserInfoDao / GroupMembersDao / AiAssistantMessagesDao /
///       AssistantSessionsDao / AssistantPersonasDao / AssistantSessionMessagesDao)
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
/// - v9:group_members.role 由 text 改为 int,存储 GroupMemberRole 枚举值
///       (OWNER=1/ADMIN=2/MEMBER=3,UNKNOWN=0 为哑值);
///       messages.messageType 由 text 改为 int,存储 ChatContentType 枚举值
///       (TEXT=0/TEXT_AND_IMAGE=1),与 proto/SQL DDL 一致。
/// - v10:ai_assistant_messages 新增 user_id 列,实现用户级隔离(避免账号切换
///       历史串扰/隐私泄露),对齐 conversations 表的 user_id 隔离模式;历史数据
///       回填匿名占位 '0',新数据由 DAO 注入真实 userId。
/// - v11:新增 assistant_sessions / assistant_personas / assistant_session_messages
///       三张表(Phase 7 人格化聊天持久化 SSOT),全部带 user_id 用户级隔离,对齐
///       v10 的隔离模式;新装用户直接建表,无历史数据回填。
/// - v14:新增 model_integrity_baselines 表(模型完整性校验基线,装载前比对)。
@DriftDatabase(
  tables: [
    Conversations,
    Messages,
    Friends,
    FriendRequests,
    UserInfos,
    GroupMembers,
    AiAssistantMessages,
    AssistantSessions,
    AssistantPersonas,
    AssistantSessionMessages,
    ModelIntegrityBaselines,
  ],
  daos: [
    ConversationsDao,
    MessagesDao,
    FriendsDao,
    FriendRequestsDao,
    UserInfoDao,
    GroupMembersDao,
    AiAssistantMessagesDao,
    AssistantSessionsDao,
    AssistantPersonasDao,
    AssistantSessionMessagesDao,
    ModelIntegrityBaselinesDao,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor])
      : super(executor ?? _openConnection());

  @override
  int get schemaVersion => 14;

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
          // v9:group_members.role 与 messages.messageType 由 text 改为 int(枚举值)。
          // group_members.role: 'owner'→1(OWNER)/'admin'→2(ADMIN)/其余→3(MEMBER)。
          // messages.messageType: 'TEXT_AND_IMAGE'→1,其余('TEXT'/'IMAGE'/'FILE'/'SYSTEM'/空)→0(TEXT)。
          // 采用与 v7/v8 一致的「rename→createTable→重建索引→CASE 映射回填→DROP old」
          // 幂等重建,并各自防御上次失败残留的 _old 表导致的"表已存在"卡死。
          if (from < 9) {
            // ── group_members.role ──
            if ((await customSelect(
              "SELECT name FROM sqlite_master "
              "WHERE type = 'table' AND name = 'group_members_old'",
            ).get())
                .isNotEmpty) {
              await customStatement('DROP TABLE IF EXISTS group_members');
              await customStatement(
                'ALTER TABLE group_members_old RENAME TO group_members',
              );
            }
            await customStatement(
              'ALTER TABLE group_members RENAME TO group_members_old',
            );
            await customStatement('DROP INDEX IF EXISTS idx_gm_group');
            await m.createTable(groupMembers);
            await customStatement(
              'CREATE INDEX idx_gm_group ON group_members (group_id)',
            );
            await customStatement('''
              INSERT INTO group_members
                (group_id, uid, username, display_name, avatar_url, role,
                 joined_at, updated_at)
              SELECT
                group_id, uid, username, display_name, avatar_url,
                CASE role
                  WHEN 'owner' THEN ${GroupMemberRole.OWNER.value}
                  WHEN 'admin' THEN ${GroupMemberRole.ADMIN.value}
                  ELSE ${GroupMemberRole.MEMBER.value}
                END,
                joined_at, updated_at
              FROM group_members_old
            ''');
            await customStatement('DROP TABLE group_members_old');

            // ── messages.messageType ──
            if ((await customSelect(
              "SELECT name FROM sqlite_master "
              "WHERE type = 'table' AND name = 'messages_old'",
            ).get())
                .isNotEmpty) {
              await customStatement('DROP TABLE IF EXISTS messages');
              await customStatement(
                'ALTER TABLE messages_old RENAME TO messages',
              );
            }
            await customStatement(
              'ALTER TABLE messages RENAME TO messages_old',
            );
            await customStatement('DROP INDEX IF EXISTS idx_msg_conv_seq');
            await m.createTable(messages);
            await customStatement(
              'CREATE INDEX idx_msg_conv_seq ON messages (conversation_id, seq)',
            );
            await customStatement('''
              INSERT INTO messages
                (local_id, conversation_id, msg_id, sender_uid, content,
                 message_type, status, client_ts, server_ts, receiver_uid, seq)
              SELECT
                local_id, conversation_id, msg_id, sender_uid, content,
                CASE message_type
                  WHEN 'TEXT_AND_IMAGE' THEN ${ChatContentType.TEXT_AND_IMAGE.value}
                  ELSE ${ChatContentType.TEXT.value}
                END,
                status, client_ts, server_ts, receiver_uid, seq
              FROM messages_old
            ''');
            await customStatement('DROP TABLE messages_old');
            // FTS5 触发器重建:messages 表被 rename + createTable 后,
            // 原 messages_ai/ad/au 触发器可能仍指向 messages_old 残留引用而失效,
            // 重建确保新消息 INSERT/UPDATE/DELETE 能继续同步到 messages_fts。
            // backfill 用 'rebuild' 全量替换 FTS 内容,保证与新 messages 表一致。
            // (与 v5 tokenize 改造采用相同修复模式)
            await Fts5Setup.create(this);
            await Fts5Setup.backfill(this);
          }
          // v10:ai_assistant_messages 新增 userId 列,实现用户级隔离(避免账号切换
          // 历史串扰/隐私泄露)。采用与 v7/v8/v9 一致的「rename→createTable→重建索引
          // →回填→DROP old」幂等重建,防御上次失败残留的 _old 表导致的"表已存在"卡死。
          // 历史遗留(升级前)数据无 userId,回填为匿名占位 '0'(与 chat_notifier 等
          // getCurrentUserId() 为 null 时兜底 '0' 一致);新数据由 DAO 注入真实 userId。
          if (from < 10) {
            if ((await customSelect(
              "SELECT name FROM sqlite_master "
              "WHERE type = 'table' AND name = 'ai_assistant_messages_old'",
            ).get())
                .isNotEmpty) {
              await customStatement('DROP TABLE IF EXISTS ai_assistant_messages');
              await customStatement(
                'ALTER TABLE ai_assistant_messages_old '
                'RENAME TO ai_assistant_messages',
              );
            }
            await customStatement(
              'ALTER TABLE ai_assistant_messages RENAME TO ai_assistant_messages_old',
            );
            // rename 会把旧索引 idx_ai_msg_user_created 一并带到 _old,导致下方
            // createTable 的 CREATE INDEX IF NOT EXISTS 因同名已存在而跳过,最终
            // DROP 旧表时一并删除 → 新表丢失索引。先清掉残留索引。
            await customStatement(
              'DROP INDEX IF EXISTS idx_ai_msg_user_created',
            );
            await m.createTable(aiAssistantMessages);
            await customStatement(
              'CREATE INDEX idx_ai_msg_user_created '
              'ON ai_assistant_messages (user_id, created_at)',
            );
            await customStatement('''
              INSERT INTO ai_assistant_messages
                (id, user_id, role, content, created_at, token_count)
              SELECT
                id, '0', role, content, created_at, token_count
              FROM ai_assistant_messages_old
            ''');
            await customStatement('DROP TABLE ai_assistant_messages_old');
          }
          // v11:新增 assistant_sessions / assistant_personas / assistant_session_messages
          // 三张表(Phase 7 人格化聊天持久化 SSOT)。全部带 user_id 用户级隔离。
          // 新装用户直接 CREATE,无历史数据回填;旧用户升级时 createTable 建空表,
          // 后续由 Repo 注入真实 userId 写入。createTable 不建索引,需显式建 3 个索引。
          if (from < 11) {
            await m.createTable(assistantSessions);
            await m.createTable(assistantPersonas);
            await m.createTable(assistantSessionMessages);
            await customStatement(
              'CREATE INDEX idx_as_session_user_updated '
              'ON assistant_sessions (user_id, updated_at)',
            );
            await customStatement(
              'CREATE INDEX idx_ap_user_order '
              'ON assistant_personas (user_id, sort_order)',
            );
            await customStatement(
              'CREATE INDEX idx_asm_session_created '
              'ON assistant_session_messages (user_id, session_id, created_at)',
            );
          }
          // v12: 全量迁移旧 ai_assistant_messages 历史到 T7 新体系
          // （assistant_sessions / assistant_session_messages）。
          //
          // 旧 ai_assistant_messages（v6 起已上线，含生产聊天历史）按 userId
          // 聚合，每用户建一个 default session（personaId='' 表示默认助手），
          // 再把消息原样拷入 assistant_session_messages（补 sessionId）。
          //
          // 旧表保留不删（安全回退）：若未来需回退到旧 Notifier 仍可读取。
          // 幂等：migrateAiAssistantHistory 以源表 ai_assistant_messages 的
          // 消息 id 做 INSERT OR IGNORE，重复调用天然幂等（不会重复搬同一行）。
          // 因此以「源表是否仍有待搬迁数据」作为唯一闸门，而非「目标表是否为空」
          // —— 否则升级前已在 v13 新表写入数据的用户，其旧 ai_assistant_messages
          // 会被永久丢弃（WR-05）。
          if (from < 12) {
            if (await _aiAssistantMessagesHasRows()) {
              await migrateAiAssistantHistory();
            }
          }
          // 注：assistant_personas.max_tokens 列随该表在 v11 建表时即已存在
          // （表定义中声明 .withDefault(2048)），不存在"旧库缺列"路径，
          // 故无需 addColumn 迁移；任何 addColumn 都会对已含列的表抛错。
          // v14:新增 model_integrity_baselines 表(模型完整性校验基线 SSOT,
          //       ModelIntegrityVerifier 装载前比对)。新装用户直接建表;
          //       旧用户升级时 createTable 建空表,基线由「下载完成写锚」/
          //       「首次装载 TOFU 锚定」/「prefs _shaKey seed」三条路径补齐,
          //       无历史数据回填。
          if (from < 14) {
            await m.createTable(modelIntegrityBaselines);
          }
        },
        // v13：无 schema 变更（仅文档/注释更新），故无 `from < 13` 迁移分支。
        // schemaVersion 提升只为对齐代码事实版本号；Drift 在 `from=12` 时
        // 不会进入任何分支，等价于空升级，不会抛 NoSuchTableError。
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

  // ── v12 历史迁移辅助 ──

  /// 旧 ai_assistant_messages 表是否有任何行（决定是否搬迁）。
  Future<bool> _aiAssistantMessagesHasRows() async {
    final rows = await customSelect(
      'SELECT COUNT(*) AS c FROM ai_assistant_messages',
    ).get();
    return ((rows.first.data['c'] as int?) ?? 0) > 0;
  }

  /// 把旧 ai_assistant_messages 历史按 userId 聚合，每用户建一个 default
  /// session 并把消息拷入 assistant_session_messages。
  ///
  /// 使用确定性 session id（'mig_' + userId）保证幂等重跑不重复建 session。
  ///
  /// 公开以便单测直接驱动（绕过 migration 时序）。
  Future<void> migrateAiAssistantHistory() async {
    // 1) 取去重 userId 列表
    final users = await customSelect(
      'SELECT DISTINCT user_id FROM ai_assistant_messages',
    ).get();
    for (final u in users) {
      final userId = (u.data['user_id'] as String?) ?? '0';
      final sessionId = 'mig_$userId';
      final now = DateTime.now().millisecondsSinceEpoch;

      // 2) 建 default session（personaId='' 表示默认助手）
      await customStatement(
        'INSERT OR IGNORE INTO assistant_sessions '
        '(id, user_id, persona_id, title, created_at, updated_at, is_archived) '
        "VALUES (?, ?, '', '历史对话', ?, ?, 0)",
        [sessionId, userId, now, now],
      );

      // 3) 拷消息（补 sessionId，其余字段原样）。INSERT OR IGNORE 保证
      //    重复调用幂等（旧消息 id 不变，不会重复插入触发 UK 冲突）。
      await customStatement(
        'INSERT OR IGNORE INTO assistant_session_messages '
        '(id, user_id, session_id, role, content, token_count, created_at) '
        'SELECT id, user_id, ?, role, content, token_count, created_at '
        'FROM ai_assistant_messages WHERE user_id = ?',
        [sessionId, userId],
      );
    }
  }
}
