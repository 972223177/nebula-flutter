import 'package:drift/drift.dart' show TypeConverter, Value;
import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/core/services/server_clock.dart';
import 'package:uuid/uuid.dart';

import 'package:nebula_flutter/generated/nebula/message_type.pbenum.dart';

/// 消息状态枚举。
enum MessageStatus {
  sending,
  sent,
  delivered,
  read,
  failed,
}

/// Drift [TypeConverter] — MessageStatus enum ↔ int
///
/// 注册到 messages_table.status 字段,把 enum.index 存为 int(0~4),
/// Drift 生成的 Row.status 直接给出 enum,DAO 不需要手动映射。
class MessageStatusConverter extends TypeConverter<MessageStatus, int> {
  const MessageStatusConverter();

  @override
  MessageStatus fromSql(int fromDb) {
    if (fromDb < 0 || fromDb >= MessageStatus.values.length) {
      return MessageStatus.sending;
    }
    return MessageStatus.values[fromDb];
  }

  @override
  int toSql(MessageStatus value) => value.index;
}

/// 消息 Domain Model。
///
/// 映射服务端 ChatMessage，支持 Drift 持久化。
/// 排序键为 serverTs（服务端分配后），降序排列。
class MessageModel {
  final String localId; // UUID v4
  final int? msgId; // 服务端 msgId（SENDING 时 null）
  final String conversationId;
  final int senderUid;
  final String content;
  final ChatContentType messageType; // ChatContentType.TEXT 默认
  final MessageStatus status;
  final int clientTs;
  final int? serverTs;
  final int? receiverUid;
  final int? seq;

  const MessageModel({
    required this.localId,
    this.msgId,
    required this.conversationId,
    required this.senderUid,
    required this.content,
    this.messageType = ChatContentType.TEXT,
    this.status = MessageStatus.sending,
    required this.clientTs,
    this.serverTs,
    this.receiverUid,
    this.seq,
  });

  /// 排序键：serverTs > clientTs。
  int get sortKey => serverTs ?? clientTs;

  // ── Proto → Domain ──

  /// 从服务端 Proto ChatMessage 创建。
  factory MessageModel.fromProto(
    dynamic msg, {
    String? localId,
    MessageStatus status = MessageStatus.sent,
  }) {
    return MessageModel(
      localId: localId ?? const Uuid().v4(),
      msgId: msg.msgId?.toInt(),
      conversationId: msg.conversationId,
      senderUid: msg.senderUid?.toInt() ?? 0,
      content: msg.content ?? '',
      messageType: msg.messageType ?? ChatContentType.TEXT,
      status: status,
      clientTs: msg.clientTs?.toInt() ?? serverClock.nowMs(),
      serverTs: msg.serverTs?.toInt(),
      receiverUid: msg.receiverUid?.toInt(),
      seq: null, // ChatMessage 不包含 seq，在 send 响应中由外层设置
    );
  }

  static ChatContentType _parseContentType(dynamic value) {
    if (value == null) return ChatContentType.TEXT;
    if (value is int) {
      return ChatContentType.valueOf(value) ?? ChatContentType.TEXT;
    }
    if (value is String) {
      // 兼容旧缓存:历史 'TEXT_AND_IMAGE' 有对应枚举,其余('TEXT'/'IMAGE'/'FILE'/'SYSTEM')→TEXT。
      return value == 'TEXT_AND_IMAGE'
          ? ChatContentType.TEXT_AND_IMAGE
          : ChatContentType.TEXT;
    }
    return ChatContentType.TEXT;
  }

  // ── Drift ↔ Domain ──

  /// Domain → Drift Companion（DAO upsert 用）
  ///
  /// status 字段: `Value(status)` 因为是 `intEnum<MessageStatus>` 字段,
  /// Drift 通过 MessageStatusConverter 自动转换 enum ↔ int。
  MessagesCompanion toCompanion() {
    return MessagesCompanion(
      localId: Value(localId),
      conversationId: Value(conversationId),
      msgId: Value(msgId),
      senderUid: Value(senderUid),
      content: Value(content),
      messageType: Value(messageType.value),
      status: Value(status),
      clientTs: Value(clientTs),
      serverTs: Value(serverTs),
      receiverUid: Value(receiverUid),
      seq: Value(seq),
    );
  }

  /// Drift Row → Domain（status 已经是 enum,直接赋值）
  factory MessageModel.fromDrift(Message data) {
    return MessageModel(
      localId: data.localId,
      msgId: data.msgId,
      conversationId: data.conversationId,
      senderUid: data.senderUid,
      content: data.content,
      messageType: ChatContentType.valueOf(data.messageType) ?? ChatContentType.TEXT,
      status: data.status,
      clientTs: data.clientTs,
      serverTs: data.serverTs,
      receiverUid: data.receiverUid,
      seq: data.seq,
    );
  }

  // ── 不可变更新 ──

  MessageModel copyWith({
    int? msgId,
    String? content,
    MessageStatus? status,
    int? serverTs,
    int? seq,
    int? clientTs,
  }) {
    return MessageModel(
      localId: localId,
      msgId: msgId ?? this.msgId,
      conversationId: conversationId,
      senderUid: senderUid,
      content: content ?? this.content,
      messageType: messageType,
      status: status ?? this.status,
      clientTs: clientTs ?? this.clientTs,
      serverTs: serverTs ?? this.serverTs,
      receiverUid: receiverUid,
      seq: seq ?? this.seq,
    );
  }

  // ── JSON 兼容（保留用于调试日志） ──

  factory MessageModel.fromJson(Map<String, dynamic> json) {
    return MessageModel(
      localId: json['localId'] as String? ?? '',
      msgId: json['msgId'] as int?,
      conversationId: json['conversationId'] as String? ?? '',
      senderUid: json['senderUid'] as int? ?? 0,
      content: json['content'] as String? ?? '',
      messageType: _parseContentType(json['messageType']),
      status: _parseStatus(json['status'] as String?),
      clientTs: json['clientTs'] as int? ?? serverClock.nowMs(),
      serverTs: json['serverTs'] as int?,
      receiverUid: json['receiverUid'] as int?,
      seq: json['seq'] as int?,
    );
  }

  static MessageStatus _parseStatus(String? s) {
    switch (s) {
      case 'sending':
        return MessageStatus.sending;
      case 'sent':
        return MessageStatus.sent;
      case 'delivered':
        return MessageStatus.delivered;
      case 'read':
        return MessageStatus.read;
      case 'failed':
        return MessageStatus.failed;
      default:
        return MessageStatus.sending;
    }
  }

  Map<String, dynamic> toJson() => {
        'localId': localId,
        'msgId': msgId,
        'conversationId': conversationId,
        'senderUid': senderUid,
        'content': content,
        'messageType': messageType.value,
        'status': status.name,
        'clientTs': clientTs,
        'serverTs': serverTs,
        'receiverUid': receiverUid,
        'seq': seq,
      };
}

/// pull 去重映射结果：`msgId` → 本地已存在行的 `(localId, status)`。
///
/// 由 [MessagesDao.findExistingByMsgIds] 提供，供 [mapPulledMessages] 复用
/// 原 `localId` 与状态，避免同一条消息因 PK 不同而重复落库。
typedef PulledMsgDedup = Map<int, ({String localId, MessageStatus status})>;

/// 把服务端 pull 回来的多条消息转 Domain 模型，并按 `msgId` 去重。
///
/// [existingByMsgId] 命中本地已存在行时复用其 `localId`、沿用其当前状态
/// （避免重复气泡与已读回退为 `sent`）；未命中才生成新 `localId`。
///
/// 两个 pull 落库点（chatNotifier 同步 / 重连补偿）共用，保证去重逻辑一致。
List<MessageModel> mapPulledMessages(
  List<dynamic> protos,
  PulledMsgDedup existingByMsgId,
) {
  return protos.map((m) {
    final msgId = m.msgId?.toInt() ?? 0;
    final hit = msgId > 0 ? existingByMsgId[msgId] : null;
    return MessageModel.fromProto(
      m,
      localId: hit?.localId,
      status: hit?.status ?? MessageStatus.sent,
    );
  }).toList();
}
