import 'package:drift/drift.dart' show Value;
import 'package:nebula_flutter/core/services/local/database.dart';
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

  // ── Drift ↔ Domain ──

  /// Domain → Drift Companion（DAO upsert 用）
  ///
  /// 所有字段显式用 `Value(...)` 包裹；nullable 字段传 `Value(null)` 表示显式 null。
  ConversationsCompanion toCompanion() {
    return ConversationsCompanion(
      conversationId: Value(conversationId),
      userId: Value(userId.toString()),
      type: Value(type.value),
      name: Value(name),
      avatarUrl: Value(avatarUrl),
      lastMessagePreview: Value(lastMessagePreview),
      lastMessageTs: Value(lastMessageTs),
      lastUpdatedAt: Value(lastUpdatedAt),
      unreadCount: Value(unreadCount),
      lastReadMsgId: Value(lastReadMsgId),
    );
  }

  /// Drift Row → Domain
  factory ConversationModel.fromDrift(Conversation data) {
    return ConversationModel(
      conversationId: data.conversationId,
      userId: int.parse(data.userId),
      type: ConversationType.valueOf(data.type) ?? ConversationType.PRIVATE,
      name: data.name,
      avatarUrl: data.avatarUrl,
      lastMessagePreview: data.lastMessagePreview,
      lastMessageTs: data.lastMessageTs,
      lastMessageSenderUid: null, // conversations 表未存此字段,DAO 边界丢弃
      lastUpdatedAt: data.lastUpdatedAt,
      unreadCount: data.unreadCount,
      lastReadMsgId: data.lastReadMsgId,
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
