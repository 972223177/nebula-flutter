// This is a generated file - do not edit.
//
// Generated from nebula/message/message.proto.

// @dart = 3.3

// ignore_for_file: annotate_overrides, camel_case_types, comment_references
// ignore_for_file: constant_identifier_names
// ignore_for_file: curly_braces_in_flow_control_structures
// ignore_for_file: deprecated_member_use_from_same_package, library_prefixes
// ignore_for_file: non_constant_identifier_names, prefer_relative_imports

import 'dart:core' as $core;

import 'package:fixnum/fixnum.dart' as $fixnum;
import 'package:protobuf/protobuf.dart' as $pb;

import '../message_type.pbenum.dart' as $0;

export 'package:protobuf/protobuf.dart' show GeneratedMessageGenericExtensions;

/// ---- message/pull ----
/// 拉取消息请求：客户端分页拉取会话历史消息
class PullMessagesReq extends $pb.GeneratedMessage {
  factory PullMessagesReq({
    $core.String? conversationId,
    $fixnum.Int64? cursor,
    $core.int? limit,
    $core.String? direction,
  }) {
    final result = create();
    if (conversationId != null) result.conversationId = conversationId;
    if (cursor != null) result.cursor = cursor;
    if (limit != null) result.limit = limit;
    if (direction != null) result.direction = direction;
    return result;
  }

  PullMessagesReq._();

  factory PullMessagesReq.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory PullMessagesReq.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'PullMessagesReq',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.message'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'conversationId')
    ..aInt64(2, _omitFieldNames ? '' : 'cursor')
    ..aI(3, _omitFieldNames ? '' : 'limit')
    ..aOS(4, _omitFieldNames ? '' : 'direction')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  PullMessagesReq clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  PullMessagesReq copyWith(void Function(PullMessagesReq) updates) =>
      super.copyWith((message) => updates(message as PullMessagesReq))
          as PullMessagesReq;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static PullMessagesReq create() => PullMessagesReq._();
  @$core.override
  PullMessagesReq createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static PullMessagesReq getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<PullMessagesReq>(create);
  static PullMessagesReq? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get conversationId => $_getSZ(0);
  @$pb.TagNumber(1)
  set conversationId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasConversationId() => $_has(0);
  @$pb.TagNumber(1)
  void clearConversationId() => $_clearField(1);

  @$pb.TagNumber(2)
  $fixnum.Int64 get cursor => $_getI64(1);
  @$pb.TagNumber(2)
  set cursor($fixnum.Int64 value) => $_setInt64(1, value);
  @$pb.TagNumber(2)
  $core.bool hasCursor() => $_has(1);
  @$pb.TagNumber(2)
  void clearCursor() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.int get limit => $_getIZ(2);
  @$pb.TagNumber(3)
  set limit($core.int value) => $_setSignedInt32(2, value);
  @$pb.TagNumber(3)
  $core.bool hasLimit() => $_has(2);
  @$pb.TagNumber(3)
  void clearLimit() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.String get direction => $_getSZ(3);
  @$pb.TagNumber(4)
  set direction($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasDirection() => $_has(3);
  @$pb.TagNumber(4)
  void clearDirection() => $_clearField(4);
}

/// 拉取消息响应
class PullMessagesResp extends $pb.GeneratedMessage {
  factory PullMessagesResp({
    $core.Iterable<ChatMessage>? messages,
    $core.bool? hasMore,
  }) {
    final result = create();
    if (messages != null) result.messages.addAll(messages);
    if (hasMore != null) result.hasMore = hasMore;
    return result;
  }

  PullMessagesResp._();

  factory PullMessagesResp.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory PullMessagesResp.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'PullMessagesResp',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.message'),
      createEmptyInstance: create)
    ..pPM<ChatMessage>(1, _omitFieldNames ? '' : 'messages',
        subBuilder: ChatMessage.create)
    ..aOB(2, _omitFieldNames ? '' : 'hasMore')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  PullMessagesResp clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  PullMessagesResp copyWith(void Function(PullMessagesResp) updates) =>
      super.copyWith((message) => updates(message as PullMessagesResp))
          as PullMessagesResp;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static PullMessagesResp create() => PullMessagesResp._();
  @$core.override
  PullMessagesResp createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static PullMessagesResp getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<PullMessagesResp>(create);
  static PullMessagesResp? _defaultInstance;

  @$pb.TagNumber(1)
  $pb.PbList<ChatMessage> get messages => $_getList(0);

  @$pb.TagNumber(2)
  $core.bool get hasMore => $_getBF(1);
  @$pb.TagNumber(2)
  set hasMore($core.bool value) => $_setBool(1, value);
  @$pb.TagNumber(2)
  $core.bool hasHasMore() => $_has(1);
  @$pb.TagNumber(2)
  void clearHasMore() => $_clearField(2);
}

/// 聊天消息结构
/// 客户端通过 sender_uid / receiver_id 配合 user/batchGet 展示用户信息（D-Phase6-02）。
class ChatMessage extends $pb.GeneratedMessage {
  factory ChatMessage({
    $fixnum.Int64? msgId,
    $core.String? conversationId,
    $fixnum.Int64? senderUid,
    $0.ChatContentType? messageType,
    $core.String? content,
    $core.List<$core.int>? payload,
    $fixnum.Int64? clientTs,
    $fixnum.Int64? serverTs,
    $fixnum.Int64? receiverUid,
  }) {
    final result = create();
    if (msgId != null) result.msgId = msgId;
    if (conversationId != null) result.conversationId = conversationId;
    if (senderUid != null) result.senderUid = senderUid;
    if (messageType != null) result.messageType = messageType;
    if (content != null) result.content = content;
    if (payload != null) result.payload = payload;
    if (clientTs != null) result.clientTs = clientTs;
    if (serverTs != null) result.serverTs = serverTs;
    if (receiverUid != null) result.receiverUid = receiverUid;
    return result;
  }

  ChatMessage._();

  factory ChatMessage.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory ChatMessage.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ChatMessage',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.message'),
      createEmptyInstance: create)
    ..aInt64(1, _omitFieldNames ? '' : 'msgId')
    ..aOS(2, _omitFieldNames ? '' : 'conversationId')
    ..aInt64(3, _omitFieldNames ? '' : 'senderUid')
    ..aE<$0.ChatContentType>(6, _omitFieldNames ? '' : 'messageType',
        enumValues: $0.ChatContentType.values)
    ..aOS(7, _omitFieldNames ? '' : 'content')
    ..a<$core.List<$core.int>>(
        8, _omitFieldNames ? '' : 'payload', $pb.PbFieldType.OY)
    ..aInt64(9, _omitFieldNames ? '' : 'clientTs')
    ..aInt64(10, _omitFieldNames ? '' : 'serverTs')
    ..aInt64(11, _omitFieldNames ? '' : 'receiverUid')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ChatMessage clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ChatMessage copyWith(void Function(ChatMessage) updates) =>
      super.copyWith((message) => updates(message as ChatMessage))
          as ChatMessage;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static ChatMessage create() => ChatMessage._();
  @$core.override
  ChatMessage createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static ChatMessage getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<ChatMessage>(create);
  static ChatMessage? _defaultInstance;

  @$pb.TagNumber(1)
  $fixnum.Int64 get msgId => $_getI64(0);
  @$pb.TagNumber(1)
  set msgId($fixnum.Int64 value) => $_setInt64(0, value);
  @$pb.TagNumber(1)
  $core.bool hasMsgId() => $_has(0);
  @$pb.TagNumber(1)
  void clearMsgId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get conversationId => $_getSZ(1);
  @$pb.TagNumber(2)
  set conversationId($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasConversationId() => $_has(1);
  @$pb.TagNumber(2)
  void clearConversationId() => $_clearField(2);

  @$pb.TagNumber(3)
  $fixnum.Int64 get senderUid => $_getI64(2);
  @$pb.TagNumber(3)
  set senderUid($fixnum.Int64 value) => $_setInt64(2, value);
  @$pb.TagNumber(3)
  $core.bool hasSenderUid() => $_has(2);
  @$pb.TagNumber(3)
  void clearSenderUid() => $_clearField(3);

  @$pb.TagNumber(6)
  $0.ChatContentType get messageType => $_getN(3);
  @$pb.TagNumber(6)
  set messageType($0.ChatContentType value) => $_setField(6, value);
  @$pb.TagNumber(6)
  $core.bool hasMessageType() => $_has(3);
  @$pb.TagNumber(6)
  void clearMessageType() => $_clearField(6);

  @$pb.TagNumber(7)
  $core.String get content => $_getSZ(4);
  @$pb.TagNumber(7)
  set content($core.String value) => $_setString(4, value);
  @$pb.TagNumber(7)
  $core.bool hasContent() => $_has(4);
  @$pb.TagNumber(7)
  void clearContent() => $_clearField(7);

  @$pb.TagNumber(8)
  $core.List<$core.int> get payload => $_getN(5);
  @$pb.TagNumber(8)
  set payload($core.List<$core.int> value) => $_setBytes(5, value);
  @$pb.TagNumber(8)
  $core.bool hasPayload() => $_has(5);
  @$pb.TagNumber(8)
  void clearPayload() => $_clearField(8);

  @$pb.TagNumber(9)
  $fixnum.Int64 get clientTs => $_getI64(6);
  @$pb.TagNumber(9)
  set clientTs($fixnum.Int64 value) => $_setInt64(6, value);
  @$pb.TagNumber(9)
  $core.bool hasClientTs() => $_has(6);
  @$pb.TagNumber(9)
  void clearClientTs() => $_clearField(9);

  @$pb.TagNumber(10)
  $fixnum.Int64 get serverTs => $_getI64(7);
  @$pb.TagNumber(10)
  set serverTs($fixnum.Int64 value) => $_setInt64(7, value);
  @$pb.TagNumber(10)
  $core.bool hasServerTs() => $_has(7);
  @$pb.TagNumber(10)
  void clearServerTs() => $_clearField(10);

  @$pb.TagNumber(11)
  $fixnum.Int64 get receiverUid => $_getI64(8);
  @$pb.TagNumber(11)
  set receiverUid($fixnum.Int64 value) => $_setInt64(8, value);
  @$pb.TagNumber(11)
  $core.bool hasReceiverUid() => $_has(8);
  @$pb.TagNumber(11)
  void clearReceiverUid() => $_clearField(11);
}

/// ---- message/read ----
/// 已读报告请求：客户端上报已读到哪条消息
/// 此接口响应不包含业务数据（无 result 字段），仅通过 Response.code 和 Response.msg 表示操作结果；
/// 已读回执通过 PUSH 推送（ReadReceiptPayload）告知对方，不走本接口的响应
class ReadReportReq extends $pb.GeneratedMessage {
  factory ReadReportReq({
    $core.String? conversationId,
    $fixnum.Int64? lastReadMsgId,
  }) {
    final result = create();
    if (conversationId != null) result.conversationId = conversationId;
    if (lastReadMsgId != null) result.lastReadMsgId = lastReadMsgId;
    return result;
  }

  ReadReportReq._();

  factory ReadReportReq.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory ReadReportReq.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ReadReportReq',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.message'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'conversationId')
    ..aInt64(2, _omitFieldNames ? '' : 'lastReadMsgId')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ReadReportReq clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ReadReportReq copyWith(void Function(ReadReportReq) updates) =>
      super.copyWith((message) => updates(message as ReadReportReq))
          as ReadReportReq;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static ReadReportReq create() => ReadReportReq._();
  @$core.override
  ReadReportReq createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static ReadReportReq getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<ReadReportReq>(create);
  static ReadReportReq? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get conversationId => $_getSZ(0);
  @$pb.TagNumber(1)
  set conversationId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasConversationId() => $_has(0);
  @$pb.TagNumber(1)
  void clearConversationId() => $_clearField(1);

  @$pb.TagNumber(2)
  $fixnum.Int64 get lastReadMsgId => $_getI64(1);
  @$pb.TagNumber(2)
  set lastReadMsgId($fixnum.Int64 value) => $_setInt64(1, value);
  @$pb.TagNumber(2)
  $core.bool hasLastReadMsgId() => $_has(1);
  @$pb.TagNumber(2)
  void clearLastReadMsgId() => $_clearField(2);
}

/// 已读回执推送 payload（PUSH EventType=READ_RECEIPT）
/// 私聊场景下，接收方读了消息后推送给发送者。
class ReadReceiptPayload extends $pb.GeneratedMessage {
  factory ReadReceiptPayload({
    $core.String? conversationId,
    $fixnum.Int64? readerUid,
    $fixnum.Int64? msgId,
  }) {
    final result = create();
    if (conversationId != null) result.conversationId = conversationId;
    if (readerUid != null) result.readerUid = readerUid;
    if (msgId != null) result.msgId = msgId;
    return result;
  }

  ReadReceiptPayload._();

  factory ReadReceiptPayload.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory ReadReceiptPayload.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ReadReceiptPayload',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.message'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'conversationId')
    ..aInt64(2, _omitFieldNames ? '' : 'readerUid')
    ..aInt64(3, _omitFieldNames ? '' : 'msgId')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ReadReceiptPayload clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ReadReceiptPayload copyWith(void Function(ReadReceiptPayload) updates) =>
      super.copyWith((message) => updates(message as ReadReceiptPayload))
          as ReadReceiptPayload;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static ReadReceiptPayload create() => ReadReceiptPayload._();
  @$core.override
  ReadReceiptPayload createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static ReadReceiptPayload getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<ReadReceiptPayload>(create);
  static ReadReceiptPayload? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get conversationId => $_getSZ(0);
  @$pb.TagNumber(1)
  set conversationId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasConversationId() => $_has(0);
  @$pb.TagNumber(1)
  void clearConversationId() => $_clearField(1);

  @$pb.TagNumber(2)
  $fixnum.Int64 get readerUid => $_getI64(1);
  @$pb.TagNumber(2)
  set readerUid($fixnum.Int64 value) => $_setInt64(1, value);
  @$pb.TagNumber(2)
  $core.bool hasReaderUid() => $_has(1);
  @$pb.TagNumber(2)
  void clearReaderUid() => $_clearField(2);

  @$pb.TagNumber(3)
  $fixnum.Int64 get msgId => $_getI64(2);
  @$pb.TagNumber(3)
  set msgId($fixnum.Int64 value) => $_setInt64(2, value);
  @$pb.TagNumber(3)
  $core.bool hasMsgId() => $_has(2);
  @$pb.TagNumber(3)
  void clearMsgId() => $_clearField(3);
}

/// ---- message/delivery-ack ----
/// 交付回执推送 payload（PUSH EventType=DELIVERY_ACK）
/// 推送给发送者，告知消息已投递到接收方设备。
class DeliveryAckPayload extends $pb.GeneratedMessage {
  factory DeliveryAckPayload({
    $fixnum.Int64? msgId,
    $core.String? conversationId,
  }) {
    final result = create();
    if (msgId != null) result.msgId = msgId;
    if (conversationId != null) result.conversationId = conversationId;
    return result;
  }

  DeliveryAckPayload._();

  factory DeliveryAckPayload.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory DeliveryAckPayload.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'DeliveryAckPayload',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.message'),
      createEmptyInstance: create)
    ..aInt64(1, _omitFieldNames ? '' : 'msgId')
    ..aOS(2, _omitFieldNames ? '' : 'conversationId')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  DeliveryAckPayload clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  DeliveryAckPayload copyWith(void Function(DeliveryAckPayload) updates) =>
      super.copyWith((message) => updates(message as DeliveryAckPayload))
          as DeliveryAckPayload;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static DeliveryAckPayload create() => DeliveryAckPayload._();
  @$core.override
  DeliveryAckPayload createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static DeliveryAckPayload getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<DeliveryAckPayload>(create);
  static DeliveryAckPayload? _defaultInstance;

  @$pb.TagNumber(1)
  $fixnum.Int64 get msgId => $_getI64(0);
  @$pb.TagNumber(1)
  set msgId($fixnum.Int64 value) => $_setInt64(0, value);
  @$pb.TagNumber(1)
  $core.bool hasMsgId() => $_has(0);
  @$pb.TagNumber(1)
  void clearMsgId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get conversationId => $_getSZ(1);
  @$pb.TagNumber(2)
  set conversationId($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasConversationId() => $_has(1);
  @$pb.TagNumber(2)
  void clearConversationId() => $_clearField(2);
}

/// ---- message/seq ----
/// 查询会话最新序列号请求：客户端用来检测序列号间隙
class MessageSeqReq extends $pb.GeneratedMessage {
  factory MessageSeqReq({
    $core.String? conversationId,
  }) {
    final result = create();
    if (conversationId != null) result.conversationId = conversationId;
    return result;
  }

  MessageSeqReq._();

  factory MessageSeqReq.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory MessageSeqReq.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'MessageSeqReq',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.message'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'conversationId')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  MessageSeqReq clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  MessageSeqReq copyWith(void Function(MessageSeqReq) updates) =>
      super.copyWith((message) => updates(message as MessageSeqReq))
          as MessageSeqReq;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static MessageSeqReq create() => MessageSeqReq._();
  @$core.override
  MessageSeqReq createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static MessageSeqReq getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<MessageSeqReq>(create);
  static MessageSeqReq? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get conversationId => $_getSZ(0);
  @$pb.TagNumber(1)
  set conversationId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasConversationId() => $_has(0);
  @$pb.TagNumber(1)
  void clearConversationId() => $_clearField(1);
}

/// 查询会话最新序列号响应
class MessageSeqResp extends $pb.GeneratedMessage {
  factory MessageSeqResp({
    $fixnum.Int64? seq,
  }) {
    final result = create();
    if (seq != null) result.seq = seq;
    return result;
  }

  MessageSeqResp._();

  factory MessageSeqResp.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory MessageSeqResp.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'MessageSeqResp',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.message'),
      createEmptyInstance: create)
    ..aInt64(1, _omitFieldNames ? '' : 'seq')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  MessageSeqResp clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  MessageSeqResp copyWith(void Function(MessageSeqResp) updates) =>
      super.copyWith((message) => updates(message as MessageSeqResp))
          as MessageSeqResp;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static MessageSeqResp create() => MessageSeqResp._();
  @$core.override
  MessageSeqResp createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static MessageSeqResp getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<MessageSeqResp>(create);
  static MessageSeqResp? _defaultInstance;

  @$pb.TagNumber(1)
  $fixnum.Int64 get seq => $_getI64(0);
  @$pb.TagNumber(1)
  set seq($fixnum.Int64 value) => $_setInt64(0, value);
  @$pb.TagNumber(1)
  $core.bool hasSeq() => $_has(0);
  @$pb.TagNumber(1)
  void clearSeq() => $_clearField(1);
}

const $core.bool _omitFieldNames =
    $core.bool.fromEnvironment('protobuf.omit_field_names');
const $core.bool _omitMessageNames =
    $core.bool.fromEnvironment('protobuf.omit_message_names');
