/// 会话列表的 push 事件处理(单一职责)。
///
/// 拆出此 handler 的动机:
///   - 原 `ConversationListNotifier` 混了 push 处理 / stream 订阅 / 服务端拉取
///   - push 处理涉及"读已有会话 → 决定 upsert vs updateMetadata → 未读累加"等
///     多步骤业务逻辑,与 Notifier 主干无关
///
/// 拆出后:
///   - `handleChatMessage`:    CHAT_MESSAGE 推送 → 写库 + 累加未读
///   - `handleGroupCreated`:   GROUP_CREATED 推送 → 创建群组会话
///   - `handleGroupInvited`:   GROUP_INVITED 推送 → 创建群组会话
///   - `handleGroupDissolved`: GROUP_DISSOLVED 推送 → 删除会话
///   - `handleFriendAccepted`: FRIEND_ACCEPTED 推送 → 创建私聊会话
///
/// 不持有 state,handler 内通过 [Ref] 读 dao / repo。
library;

import 'package:fixnum/fixnum.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nebula_flutter/core/constants/api_methods.dart';
import 'package:nebula_flutter/core/services/active_chat_registry.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec_provider.dart';
import 'package:nebula_flutter/core/services/local/database_provider.dart';
import 'package:nebula_flutter/core/services/server_clock.dart';
import 'package:nebula_flutter/core/utils/nebula_logger.dart';
import 'package:nebula_flutter/core/utils/string_utils.dart';
import 'package:nebula_flutter/features/chat/data/models/message_model.dart';
import 'package:nebula_flutter/features/conversation/data/conversation_id_utils.dart';
import 'package:nebula_flutter/features/conversation/data/models/conversation_model.dart';
import 'package:nebula_flutter/generated/nebula/conversation/conversation.pb.dart';
import 'package:nebula_flutter/generated/nebula/friend/friend.pb.dart';
import 'package:nebula_flutter/generated/nebula/message/message.pb.dart';
import 'package:nebula_flutter/generated/nebula/user/user.pb.dart';

const _log = NebulaLogger('ConversationPushHandler');

/// 把 uid 截断为最多 4 位可读前缀，避免 uid < 4 位时 `substring(0,4)` 抛 RangeError。
String _safeUidPrefix(int uid) {
  final s = uid.toString();
  return s.length >= 4 ? s.substring(0, 4) : s;
}

/// 处理一条 CHAT_MESSAGE push 事件。
///
/// 业务逻辑:
///   1. 写入消息到 messages 表（localId=clientMessageId，upsert 幂等）
///   2. 更新会话元数据（preview/timestamp），首次 push 时创建会话
///   3. 如果用户**不在**该会话的 chat 页面，累加未读
///
/// 注意:[ChatMessage] push payload 只带 senderUid 不带昵称,首次创建会话时
/// 必须查 friends 表。未找到时走 user/batchGet 查询,再 fallback 为格式化 uid。
Future<void> handleChatMessage(Ref ref, ChatMessage msg, String userId) async {
  // 1. 写入消息表（localId=clientMessageId，upsert 按 PK 覆盖，幂等）
  final messagesDao = ref.read(messagesDaoProvider);
  final messageModel = MessageModel.fromProto(
    msg,
    status: MessageStatus.delivered,
  );
  await messagesDao.upsert(messageModel);

  // 2. 更新会话表
  final dao = ref.read(conversationsDaoProvider);
  final currentUserId = int.tryParse(userId) ?? 0;

  // 关键判断:用户正在 chat 页面浏览该会话时,新到达消息不累加未读。
  final isCurrentlyViewing =
      ref.read(activeChatRegistryProvider).contains(msg.conversationId);

  // 找已有会话(用于决定 upsert vs updateMetadata,并保留 displayName/type/userId)
  final existing = await dao.findById(msg.conversationId);

  // 串行:先确保会话存在,再 incrementUnread(顺序错乱会导致"会话未创建时
  // incrementUnread 影响 0 行")。
  if (existing == null) {
    final peerName = await _resolvePeerName(
      ref,
      msg.conversationId,
      currentUserId,
    );
    final newModel = ConversationModel(
      conversationId: msg.conversationId,
      userId: currentUserId,
      type: 'single',
      name: peerName,
      lastMessagePreview: msg.content,
      lastMessageTs: msg.serverTs.toInt(),
      lastUpdatedAt: msg.serverTs.toInt(),
      unreadCount: 0,
    );
    await dao.upsert(newModel);
  } else {
    // 后续 push:只更新元数据,不覆盖 unreadCount(由 incrementUnread 维护)
    // 若存量会话 name 为 null(陌生人首次创建时旧版本未补),顺带写入。
    final resolvedName =
        existing.name ??
        await _resolvePeerName(ref, msg.conversationId, currentUserId);
    await dao.upsert(
      existing.copyWith(
        lastMessagePreview: msg.content,
        lastMessageTs: msg.serverTs.toInt(),
        lastUpdatedAt: msg.serverTs.toInt(),
        name: resolvedName,
      ),
      preserveUnreadCount: true,
    );
  }

  // 3. 未读累加:仅在"非活跃 chat"时执行
  if (!isCurrentlyViewing) {
    await dao.incrementUnread(msg.conversationId);
  }
}

/// 从 friends 表查对方显示名,查不到时走 user/batchGet 查询。
///
/// 单聊会话 conversationId 格式为 "private:uid1:uid2"(兼容 "uid1_uid2"),
/// 提取非当前用户的 uid 并从 friends 表查显示名。
///
/// 非好友(陌生人场景):调 user/batchGet 查 displayName,再 fallback 格式化 uid。
Future<String?> _resolvePeerName(
  Ref ref,
  String conversationId,
  int currentUserId,
) async {
  final peerUid = ConversationIdUtils.extractPeerUid(
    conversationId,
    currentUserId,
  );
  if (peerUid == null) return null;

  // 1. 优先查 friends 表（好友场景）
  final friendsDao = ref.read(friendsDaoProvider);
  final friend = await friendsDao.findByUid(currentUserId.toString(), peerUid);
  if (isNonEmpty(friend?.display)) return friend!.display;

  // 2. 非好友:调 user/batchGet 查 displayName
  try {
    final codec = ref.read(grpcCodecProvider);
    final resp = await codec.sendRequest<BatchIdRequest, BatchGetUserResp>(
      method: ApiMethods.userBatchGet,
      request: BatchIdRequest(uids: [Int64(peerUid)]),
      fromBuffer: BatchGetUserResp.fromBuffer,
    );
    if (resp.users.isNotEmpty) {
      final display = resp.users.first.displayName;
      if (isNonEmpty(display)) return display;
      final username = resp.users.first.username;
      if (isNonEmpty(username)) return username;
    }
  } catch (e) {
    _log.debug('批量查询用户信息失败: $e');
  }

  // 3. 最终 fallback:格式化 uid 为可读占位（uid < 4 位时避免 RangeError）
  final uidStr = peerUid.toString();
  return '用户${uidStr.length >= 4 ? uidStr.substring(0, 4) : uidStr}';
}

// ── 群组 push → 会话表 ──

/// 处理 GROUP_CREATED push：创建群组会话记录。
///
/// 写入 conversations 表后会由 Drift Stream 自动推到会话列表 UI。
/// unreadCount=0——创建者已知自己创建了群，不需要未读提示。
/// 若会话已存在但 name 为空（初始 sync 未带群名），用 push payload 补名。
Future<void> handleGroupCreated(
  Ref ref,
  GroupCreatedPayload payload,
  int userId,
) async {
  final dao = ref.read(conversationsDaoProvider);
  final existing = await dao.findById(payload.conversationId);
  if (existing != null) {
    // 补名：初始 sync 可能未带群名，push 包含群名时补齐
    if (existing.name == null && payload.name.isNotEmpty) {
      await dao.upsert(existing.copyWith(name: payload.name),
          preserveUnreadCount: true);
    }
    return;
  }

  final now = serverClock.nowMs();
  await dao.upsert(ConversationModel(
    conversationId: payload.conversationId,
    userId: userId,
    type: 'group',
    name: payload.name,
    lastMessagePreview: '群组已创建',
    lastMessageTs: now,
    lastUpdatedAt: now,
    unreadCount: 0,
  ));
  _log.info('GROUP_CREATED: 已创建群组会话 ${payload.conversationId}');
}

/// 处理 GROUP_INVITED push：用户被邀请入群，创建群组会话记录。
///
/// unreadCount=1 作为"新群通知"提示用户有新会话。
/// 若会话已存在但 name 为空（初始 sync 未带群名），用 push payload 补名。
Future<void> handleGroupInvited(
  Ref ref,
  GroupInvitedPayload payload,
  int userId,
) async {
  final dao = ref.read(conversationsDaoProvider);
  final existing = await dao.findById(payload.conversationId);
  if (existing != null) {
    // 补名：初始 sync 可能未带群名，push 包含群名时补齐
    if (existing.name == null && payload.name.isNotEmpty) {
      await dao.upsert(existing.copyWith(name: payload.name),
          preserveUnreadCount: true);
    }
    return;
  }

  final now = serverClock.nowMs();
  await dao.upsert(ConversationModel(
    conversationId: payload.conversationId,
    userId: userId,
    type: 'group',
    name: payload.name,
    lastMessagePreview: '你被邀请加入群组',
    lastMessageTs: now,
    lastUpdatedAt: now,
    unreadCount: 1,
  ));
  _log.info('GROUP_INVITED: 已创建群组会话 ${payload.conversationId}');
}

/// 处理 GROUP_DISSOLVED push：删除群组会话记录。
///
/// 同时清理关联的消息表数据，避免残留。
Future<void> handleGroupDissolved(
  Ref ref,
  GroupDissolvedPayload payload,
) async {
  final dao = ref.read(conversationsDaoProvider);
  final messagesDao = ref.read(messagesDaoProvider);
  await dao.deleteById(payload.conversationId);
  await messagesDao.deleteByConversation(payload.conversationId);
  _log.info('GROUP_DISSOLVED: 已删除会话 ${payload.conversationId}');
}

/// 处理 FRIEND_ACCEPTED push：好友通过后创建私聊会话。
///
/// 会话创建后首条 CHAT_MESSAGE 会走正常 upsert+未读累加路径，
/// 因此此处 unreadCount=0 作为空壳会话即可。
/// 若会话已存在（首次同步/CHAT_MESSAGE 已先到达），跳过写入。
Future<void> handleFriendAccepted(
  Ref ref,
  FriendAcceptedPayload payload,
  int userId,
) async {
  final friendUid = payload.uid.toInt();
  if (friendUid <= 0) return;

  final conversationId =
      ConversationIdUtils.buildPrivateConversationId(userId, friendUid);

  final dao = ref.read(conversationsDaoProvider);
  final existing = await dao.findById(conversationId);
  if (existing != null) return;

  // 从 friends 表取显示名
  final friendsDao = ref.read(friendsDaoProvider);
  final friend = await friendsDao.findByUid(userId.toString(), friendUid);
  final displayName = friend?.display.isNotEmpty == true
      ? friend!.display
      : '用户${_safeUidPrefix(friendUid)}';

  final now = serverClock.nowMs();
  await dao.upsert(ConversationModel(
    conversationId: conversationId,
    userId: userId,
    type: 'single',
    name: displayName,
    lastMessagePreview: '你们已成为好友，开始聊天吧',
    lastMessageTs: now,
    lastUpdatedAt: now,
    unreadCount: 0,
  ));
  _log.info('FRIEND_ACCEPTED: 已创建私聊会话 $conversationId');
}
