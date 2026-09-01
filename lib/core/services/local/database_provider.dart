import 'package:flutter_riverpod/flutter_riverpod.dart';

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
import 'package:nebula_flutter/core/services/local/database.dart';

/// AppDatabase Provider — 单例，ProviderContainer 内唯一引用。
///
/// 不在 main.dart 中手动创建 `AppDatabase()`，避免多引用导致的 dispose 顺序问题。
final appDatabaseProvider = Provider<AppDatabase>((ref) => AppDatabase());

/// 7 个 DAO Provider — Notifier 通过 ref.watch 注入
final conversationsDaoProvider = Provider<ConversationsDao>(
  (ref) => ref.watch(appDatabaseProvider).conversationsDao,
);

final messagesDaoProvider = Provider<MessagesDao>(
  (ref) => ref.watch(appDatabaseProvider).messagesDao,
);

final friendsDaoProvider = Provider<FriendsDao>(
  (ref) => ref.watch(appDatabaseProvider).friendsDao,
);

final friendRequestsDaoProvider = Provider<FriendRequestsDao>(
  (ref) => ref.watch(appDatabaseProvider).friendRequestsDao,
);

final userInfoDaoProvider = Provider<UserInfoDao>(
  (ref) => ref.watch(appDatabaseProvider).userInfoDao,
);

/// 群成员 DAO Provider(Phase 7 群信息完整 SSOT)。
final groupMembersDaoProvider = Provider<GroupMembersDao>(
  (ref) => ref.watch(appDatabaseProvider).groupMembersDao,
);

/// AI 助手消息 DAO Provider（review 报告 H1 修复后引入）。
///
/// AI 助手消息改用 Drift 持久化：每条独立 INSERT，无全表序列化开销。
final aiAssistantMessagesDaoProvider = Provider<AiAssistantMessagesDao>(
  (ref) => ref.watch(appDatabaseProvider).aiAssistantMessagesDao,
);

/// Phase 7 人格化聊天：会话 / 人格 / 会话消息 DAO Provider（均带 userId 隔离）。
final assistantSessionsDaoProvider = Provider<AssistantSessionsDao>(
  (ref) => ref.watch(appDatabaseProvider).assistantSessionsDao,
);

final assistantPersonasDaoProvider = Provider<AssistantPersonasDao>(
  (ref) => ref.watch(appDatabaseProvider).assistantPersonasDao,
);

final assistantSessionMessagesDaoProvider = Provider<AssistantSessionMessagesDao>(
  (ref) => ref.watch(appDatabaseProvider).assistantSessionMessagesDao,
);

/// 模型完整性基线 DAO Provider（v14，ModelIntegrityVerifier 注入用）。
final modelIntegrityBaselinesDaoProvider = Provider<ModelIntegrityBaselinesDao>(
  (ref) => ref.watch(appDatabaseProvider).modelIntegrityBaselinesDao,
);
