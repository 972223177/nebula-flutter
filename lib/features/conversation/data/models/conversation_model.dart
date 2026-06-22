/// 会话 Domain Model。
///
/// 映射服务端 ConversationBrief，用于会话列表展示和 Hive 序列化。
class ConversationModel {
  final String conversationId;
  final int userId; // 多用户隔离字段(D-02)
  final String type; // 'single' | 'group'
  final String? name;
  final String? avatarUrl;
  final String? lastMessagePreview;
  final int? lastMessageTs;
  final int? lastMessageSenderUid;
  final int lastUpdatedAt;
  final int unreadCount;
  final int? lastReadMsgId;

  const ConversationModel({
    required this.conversationId,
    this.userId = 0, // 多用户隔离字段(D-02),02-09 切换为必填
    required this.type,
    this.name,
    this.avatarUrl,
    this.lastMessagePreview,
    this.lastMessageTs,
    this.lastMessageSenderUid,
    this.lastUpdatedAt = 0,
    this.unreadCount = 0,
    this.lastReadMsgId,
  });

  /// 显示名。
  String get displayName => name ?? conversationId;

  factory ConversationModel.fromJson(Map<String, dynamic> json) {
    return ConversationModel(
      conversationId: json['conversationId'] as String? ?? '',
      userId: json['userId'] as int? ?? 0,
      type: json['type'] as String? ?? 'single',
      name: json['name'] as String?,
      avatarUrl: json['avatarUrl'] as String?,
      lastMessagePreview: json['lastMessagePreview'] as String?,
      lastMessageTs: json['lastMessageTs'] as int?,
      lastMessageSenderUid: json['lastMessageSenderUid'] as int?,
      lastUpdatedAt: json['lastUpdatedAt'] as int? ?? 0,
      unreadCount: json['unreadCount'] as int? ?? 0,
      lastReadMsgId: json['lastReadMsgId'] as int?,
    );
  }

  Map<String, dynamic> toJson() => {
        'conversationId': conversationId,
        'userId': userId,
        'type': type,
        'name': name,
        'avatarUrl': avatarUrl,
        'lastMessagePreview': lastMessagePreview,
        'lastMessageTs': lastMessageTs,
        'lastMessageSenderUid': lastMessageSenderUid,
        'lastUpdatedAt': lastUpdatedAt,
        'unreadCount': unreadCount,
        'lastReadMsgId': lastReadMsgId,
      };

  ConversationModel copyWith({
    String? name,
    String? avatarUrl,
    String? lastMessagePreview,
    int? lastMessageTs,
    int? lastMessageSenderUid,
    int? lastUpdatedAt,
    int? unreadCount,
    int? lastReadMsgId,
  }) {
    return ConversationModel(
      conversationId: conversationId,
      userId: userId,
      type: type,
      name: name ?? this.name,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      lastMessagePreview: lastMessagePreview ?? this.lastMessagePreview,
      lastMessageTs: lastMessageTs ?? this.lastMessageTs,
      lastMessageSenderUid:
          lastMessageSenderUid ?? this.lastMessageSenderUid,
      lastUpdatedAt: lastUpdatedAt ?? this.lastUpdatedAt,
      unreadCount: unreadCount ?? this.unreadCount,
      lastReadMsgId: lastReadMsgId ?? this.lastReadMsgId,
    );
  }
}
