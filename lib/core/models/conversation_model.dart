import 'package:nebula_flutter/generated/nebula/conversation/conversation.pb.dart';

/// 会话 Domain Model。
///
/// 映射服务端 ConversationBrief，用于会话列表展示和 Drift 持久化。
///
/// 字段对齐 Drift 表 `conversations`（lib/core/services/local/tables/conversations_table.dart），
/// 三件套(toCompanion / fromDrift / copyWith)负责 Drift ↔ Domain 双向转换。
class ConversationModel {
  final String conversationId;
  final int userId; // 多用户隔离字段(D-02)
  final ConversationType type; // PRIVATE | GROUP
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
    required this.userId, // 02-09 切换为必填（多用户隔离）
    this.type = ConversationType.PRIVATE,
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

  // ── 值相等(缺陷 C-4 tile 级订阅判等) ──
  //
  // conversationByIdProvider(Riverpod family)以 == 判定是否通知依赖:
  // 列表 state 重发时所有 family 重算,但仅当本会话字段值真正变化才
  // 触发对应 tile 重建。全字段值相等。

  @override
  bool operator ==(Object other) =>
      other is ConversationModel &&
      conversationId == other.conversationId &&
      userId == other.userId &&
      type == other.type &&
      name == other.name &&
      avatarUrl == other.avatarUrl &&
      lastMessagePreview == other.lastMessagePreview &&
      lastMessageTs == other.lastMessageTs &&
      lastMessageSenderUid == other.lastMessageSenderUid &&
      lastUpdatedAt == other.lastUpdatedAt &&
      unreadCount == other.unreadCount &&
      lastReadMsgId == other.lastReadMsgId;

  @override
  int get hashCode => Object.hash(
        conversationId,
        userId,
        type,
        name,
        avatarUrl,
        lastMessagePreview,
        lastMessageTs,
        lastMessageSenderUid,
        lastUpdatedAt,
        unreadCount,
        lastReadMsgId,
      );

  // ── Proto → Domain ──

  /// 从服务端 Proto [ConversationBrief] 创建。
  factory ConversationModel.fromProto(
    ConversationBrief pb, {
    required int userId,
    int? unreadCount,
  }) {
    return ConversationModel(
      conversationId: pb.conversationId,
      userId: userId,
      type: pb.type == ConversationType.CONVERSATION_TYPE_UNKNOWN
          ? ConversationType.PRIVATE
          : pb.type,
      name: pb.name.isEmpty ? null : pb.name,
      avatarUrl: pb.avatarUrl.isEmpty ? null : pb.avatarUrl,
      lastMessagePreview:
          pb.lastMessagePreview.isEmpty ? null : pb.lastMessagePreview,
      lastMessageTs: pb.lastMessageTs == 0 ? null : pb.lastMessageTs.toInt(),
      lastUpdatedAt: pb.lastUpdatedAt.toInt(),
      unreadCount: unreadCount ?? 0,
      lastReadMsgId: pb.lastReadMsgId.toInt(),
    );
  }

  // ── 不可变更新 ──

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

  // ── JSON 兼容（保留用于调试日志） ──

  factory ConversationModel.fromJson(Map<String, dynamic> json) {
    return ConversationModel(
      conversationId: json['conversationId'] as String? ?? '',
      userId: json['userId'] as int? ?? 0,
      type: ConversationType.valueOf(json['type'] as int? ?? 0) ??
          ConversationType.PRIVATE,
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
        'type': type.value,
        'name': name,
        'avatarUrl': avatarUrl,
        'lastMessagePreview': lastMessagePreview,
        'lastMessageTs': lastMessageTs,
        'lastMessageSenderUid': lastMessageSenderUid,
        'lastUpdatedAt': lastUpdatedAt,
        'unreadCount': unreadCount,
        'lastReadMsgId': lastReadMsgId,
      };
}
