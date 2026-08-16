/// 消息搜索结果（Phase 6 G 任务）。
///
/// 跨 conversations/聊天的统一搜索返回。
/// [snippet] 包含 `<b>...</b>` 高亮标记，UI 渲染时需正确处理（转义或 RichText）。
class MessageSearchResult {
  final String localId;
  final String conversationId;
  final int senderUid;
  final int sortKey;
  final String content; // 原 content（完整）
  final String snippet; // 高亮截取片段（约 ±16 token）

  const MessageSearchResult({
    required this.localId,
    required this.conversationId,
    required this.senderUid,
    required this.sortKey,
    required this.content,
    required this.snippet,
  });
}
