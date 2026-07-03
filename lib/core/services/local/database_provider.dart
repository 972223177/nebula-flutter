import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'daos/conversations_dao.dart';
import 'daos/friend_requests_dao.dart';
import 'daos/friends_dao.dart';
import 'daos/group_members_dao.dart';
import 'daos/messages_dao.dart';
import 'daos/user_info_dao.dart';
import 'database.dart';

/// AppDatabase Provider — 单例，ProviderContainer 内唯一引用。
///
/// 不在 main.dart 中手动创建 `AppDatabase()`，避免多引用导致的 dispose 顺序问题。
final appDatabaseProvider = Provider<AppDatabase>((ref) => AppDatabase());

/// 6 个 DAO Provider — Notifier 通过 ref.watch 注入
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
