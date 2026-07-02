/// 会话列表的 push 事件处理(单一职责)。
///
/// 拆出此 handler 的动机:
///   - 原 `ConversationListNotifier` 混了 push 处理 / stream 订阅 / 服务端拉取
///   - push 处理涉及"读已有会话 → 决定 upsert vs updateMetadata → 未读累加"等
///     多步骤业务逻辑,与 Notifier 主干无关
///
/// 拆出后:
///   - `handleChatMessage`: CHAT_MESSAGE 推送 → 写库 + 累加未读
///   - `handleReadReceipt`: READ_RECEIPT 推送 → 原子 reset 未读
///
/// 不持有 state,handler 内通过 [Ref] 读 dao / repo。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nebula_flutter/core/services/active_chat_registry.dart';
import 'package:nebula_flutter/core/services/local/database_provider.dart';
import 'package:nebula_flutter/features/conversation/data/conversation_id_utils.dart';
import 'package:nebula_flutter/features/conversation/data/models/conversation_model.dart';
import 'package:nebula_flutter/generated/nebula/message/message.pb.dart';

/// 处理一条 CHAT_MESSAGE push 事件。
///
/// 业务逻辑:
///   1. 如果用户正在 chat 页面浏览该会话,只更新元数据,**不**累加未读
///   2. 否则,upsert 会话元数据 + 原子 incrementUnread
///   3. 首次 push(会话不存在):从 friends 表查对方昵称
///
/// 注意:[ChatMessage] push payload 只带 senderUid 不带昵称,首次创建会话时
/// 必须查 friends 表。未找到时 name 留 null,由 [ConversationModel.displayName]
/// 回退到 conversationId;后续用户加好友时由 ContactNotifier 触发会话元数据更新。
Future<void> handleChatMessage(Ref ref, ChatMessage msg, String userId) async {
  final dao = ref.read(conversationsDaoProvider);
  final currentUserId = int.parse(userId);

  // 关键判断:用户正在 chat 页面浏览该会话时,新到达消息不累加未读。
  // 退出 chat 页面后,push 到达才需要累加未读。
  final isCurrentlyViewing =
      ActiveChatRegistry.isActive(msg.conversationId);

  // 找已有会话(用于决定 upsert vs updateMetadata,并保留 displayName/type/userId)
  final existing = await dao.findById(msg.conversationId);

  // 串行:先确保会话存在,再 incrementUnread(顺序错乱会导致"会话未创建时
  // incrementUnread 影响 0 行")。
  if (existing == null) {
    final peerName = await _resolvePeerName(ref, msg.conversationId, currentUserId);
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
    await dao.upsert(
      existing.copyWith(
        lastMessagePreview: msg.content,
        lastMessageTs: msg.serverTs.toInt(),
        lastUpdatedAt: msg.serverTs.toInt(),
      ),
      preserveUnreadCount: true,
    );
  }

  // 未读累加:仅在"非活跃 chat"时执行
  if (!isCurrentlyViewing) {
    await dao.incrementUnread(msg.conversationId);
  }
}

/// 处理一条 READ_RECEIPT push 事件。
///
/// 对方读了我们的消息 → 我方会话未读清零。
/// 用原子 `resetUnread` 替代"读 state + copyWith + upsert",避免
/// read-modify-write 竞态。
Future<void> handleReadReceipt(Ref ref, dynamic payload) async {
  final convId = payload.conversationId as String?;
  if (convId == null) return;
  final dao = ref.read(conversationsDaoProvider);
  await dao.resetUnread(convId);
}

/// 从 friends 表查对方显示名(SSOT:不读 ContactNotifier 内存)。
///
/// 单聊会话 conversationId 格式为 "private:uid1:uid2"(兼容 "uid1_uid2"),
/// 提取非当前用户的 uid 并从 friends 表查显示名。
///
/// 未找到时返回 `null`(可能不是好友),由 [ConversationModel.displayName]
/// 回退到 conversationId。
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

  final friendsDao = ref.read(friendsDaoProvider);
  final friend = await friendsDao.findByUid(
    currentUserId.toString(),
    peerUid,
  );
  return friend?.display;
}
