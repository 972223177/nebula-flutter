import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/services/local/database_provider.dart';

/// 会话"元数据更新"通知点。
///
/// 解决的问题:会话列表的"最后一条消息预览"依赖 conversations 表的
/// `lastMessagePreview/lastMessageTs/lastUpdatedAt`。push 事件会触发
/// [ConversationListNotifier._onChatMessage] 写库,但在 chat 页面内:
/// - **自己发的消息**通过 `ChatNotifier.sendMessage` 走 messages 表 upsert,
///   **没有** push 事件 → conversations 表不会更新 → 退出 chat 页面后
///   会话列表显示**旧的**最后一条消息预览(进入 chat 页面时的快照)。
///
/// 修复:任何"消息落地"(send 成功 / push 接收)的关键路径都通过本 service
/// 通知 [ConversationListNotifier] 刷新对应会话的元数据。
///
/// 解耦:[ChatNotifier] 不直接依赖 [ConversationListNotifier](feature 内
/// 单向依赖),通过 [conversationTouchpointProvider] 这个 core 层 facade
/// 间接触达。Service 只做"通知 + 读 DAO 写元数据",无业务状态。
class ConversationTouchpoint {
  ConversationTouchpoint(this._ref);

  final Ref _ref;

  /// 通知"指定会话有了一条新消息",刷新元数据。
  ///
  /// [conversationId] 目标会话
  /// [preview] 新消息的预览(取内容前 N 个字符或单行截断)
  /// [timestamp] 消息时间戳(服务端优先;无 serverTs 时用 clientTs)
  ///
  /// 行为:
  /// - 调 `conversationsDao.updateMetadata` 原子更新预览/时间戳
  /// - **不**动 unreadCount(由 push 路径的 [ActiveChatRegistry] 逻辑控制)
  /// - 若会话不存在(updateMetadata 影响 0 行),跳过(下次 push 会创建)
  Future<void> onMessageLanded({
    required String conversationId,
    required String preview,
    required int timestamp,
  }) async {
    final dao = _ref.read(conversationsDaoProvider);
    await dao.updateMetadata(
      conversationId: conversationId,
      lastMessagePreview: preview,
      lastMessageTs: timestamp,
      lastUpdatedAt: timestamp,
    );
  }
}

final conversationTouchpointProvider =
    Provider<ConversationTouchpoint>((ref) => ConversationTouchpoint(ref));
