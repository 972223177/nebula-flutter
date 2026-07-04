// This is a generated file - do not edit.
//
// Generated from nebula/chat/chat.proto.

// @dart = 3.3

// ignore_for_file: annotate_overrides, camel_case_types, comment_references
// ignore_for_file: constant_identifier_names
// ignore_for_file: curly_braces_in_flow_control_structures
// ignore_for_file: deprecated_member_use_from_same_package, library_prefixes
// ignore_for_file: non_constant_identifier_names, prefer_relative_imports

import 'dart:core' as $core;

import 'package:fixnum/fixnum.dart' as $fixnum;
import 'package:protobuf/protobuf.dart' as $pb;

import '../conversation/conversation.pb.dart' as $0;
import '../message_type.pbenum.dart' as $1;

export 'package:protobuf/protobuf.dart' show GeneratedMessageGenericExtensions;

/// ---- chat/send ----
/// 发送消息请求
///
/// 私聊会话寻址（conversation_id 与 target_uid 二选一）：
/// - 已有会话：传 conversation_id（消息发到该会话）
/// - 懒加载：传 target_uid（服务端自动 get-or-create 私聊会话，等价于先 create_private 再 send）
///   - 适用场景：第一次给某人发消息 / 之前用 conversation/delete 删过又想恢复发消息
/// - 群聊会话：只允许传 conversation_id（群聊不支持懒加载，误传 target_uid 会因好友校验失败抛 NOT_FRIEND）
///
/// 校验规则：
/// - 私聊 + 只传 conversation_id：保持原行为，会话不存在则报 CONV_NOT_FOUND
/// - 私聊 + 只传 target_uid：懒加载创建/恢复会话，响应 conversation 字段填入 Brief
/// - 私聊 + 两个都传：以 target_uid 为准触发懒加载（conversation_id 被忽略）
/// - 私聊 + 两个都不传：CONV_NOT_FOUND
class SendMessageReq extends $pb.GeneratedMessage {
  factory SendMessageReq({
    $core.String? conversationId,
    $1.ChatContentType? messageType,
    $core.String? content,
    $core.List<$core.int>? payload,
    $fixnum.Int64? clientTs,
    $core.String? clientMessageId,
    $fixnum.Int64? targetUid,
  }) {
    final result = create();
    if (conversationId != null) result.conversationId = conversationId;
    if (messageType != null) result.messageType = messageType;
    if (content != null) result.content = content;
    if (payload != null) result.payload = payload;
    if (clientTs != null) result.clientTs = clientTs;
    if (clientMessageId != null) result.clientMessageId = clientMessageId;
    if (targetUid != null) result.targetUid = targetUid;
    return result;
  }

  SendMessageReq._();

  factory SendMessageReq.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory SendMessageReq.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'SendMessageReq',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.chat'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'conversationId')
    ..aE<$1.ChatContentType>(2, _omitFieldNames ? '' : 'messageType',
        enumValues: $1.ChatContentType.values)
    ..aOS(3, _omitFieldNames ? '' : 'content')
    ..a<$core.List<$core.int>>(
        4, _omitFieldNames ? '' : 'payload', $pb.PbFieldType.OY)
    ..aInt64(5, _omitFieldNames ? '' : 'clientTs')
    ..aOS(6, _omitFieldNames ? '' : 'clientMessageId')
    ..aInt64(7, _omitFieldNames ? '' : 'targetUid')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  SendMessageReq clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  SendMessageReq copyWith(void Function(SendMessageReq) updates) =>
      super.copyWith((message) => updates(message as SendMessageReq))
          as SendMessageReq;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static SendMessageReq create() => SendMessageReq._();
  @$core.override
  SendMessageReq createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static SendMessageReq getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<SendMessageReq>(create);
  static SendMessageReq? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get conversationId => $_getSZ(0);
  @$pb.TagNumber(1)
  set conversationId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasConversationId() => $_has(0);
  @$pb.TagNumber(1)
  void clearConversationId() => $_clearField(1);

  @$pb.TagNumber(2)
  $1.ChatContentType get messageType => $_getN(1);
  @$pb.TagNumber(2)
  set messageType($1.ChatContentType value) => $_setField(2, value);
  @$pb.TagNumber(2)
  $core.bool hasMessageType() => $_has(1);
  @$pb.TagNumber(2)
  void clearMessageType() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get content => $_getSZ(2);
  @$pb.TagNumber(3)
  set content($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasContent() => $_has(2);
  @$pb.TagNumber(3)
  void clearContent() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.List<$core.int> get payload => $_getN(3);
  @$pb.TagNumber(4)
  set payload($core.List<$core.int> value) => $_setBytes(3, value);
  @$pb.TagNumber(4)
  $core.bool hasPayload() => $_has(3);
  @$pb.TagNumber(4)
  void clearPayload() => $_clearField(4);

  @$pb.TagNumber(5)
  $fixnum.Int64 get clientTs => $_getI64(4);
  @$pb.TagNumber(5)
  set clientTs($fixnum.Int64 value) => $_setInt64(4, value);
  @$pb.TagNumber(5)
  $core.bool hasClientTs() => $_has(4);
  @$pb.TagNumber(5)
  void clearClientTs() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.String get clientMessageId => $_getSZ(5);
  @$pb.TagNumber(6)
  set clientMessageId($core.String value) => $_setString(5, value);
  @$pb.TagNumber(6)
  $core.bool hasClientMessageId() => $_has(5);
  @$pb.TagNumber(6)
  void clearClientMessageId() => $_clearField(6);

  @$pb.TagNumber(7)
  $fixnum.Int64 get targetUid => $_getI64(6);
  @$pb.TagNumber(7)
  set targetUid($fixnum.Int64 value) => $_setInt64(6, value);
  @$pb.TagNumber(7)
  $core.bool hasTargetUid() => $_has(6);
  @$pb.TagNumber(7)
  void clearTargetUid() => $_clearField(7);
}

/// 发送消息响应
class SendMessageResp extends $pb.GeneratedMessage {
  factory SendMessageResp({
    $fixnum.Int64? msgId,
    $fixnum.Int64? serverTs,
    $fixnum.Int64? seq,
    $core.String? conversationId,
    $0.ConversationBrief? conversation,
  }) {
    final result = create();
    if (msgId != null) result.msgId = msgId;
    if (serverTs != null) result.serverTs = serverTs;
    if (seq != null) result.seq = seq;
    if (conversationId != null) result.conversationId = conversationId;
    if (conversation != null) result.conversation = conversation;
    return result;
  }

  SendMessageResp._();

  factory SendMessageResp.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory SendMessageResp.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'SendMessageResp',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.chat'),
      createEmptyInstance: create)
    ..aInt64(1, _omitFieldNames ? '' : 'msgId')
    ..aInt64(2, _omitFieldNames ? '' : 'serverTs')
    ..aInt64(3, _omitFieldNames ? '' : 'seq')
    ..aOS(4, _omitFieldNames ? '' : 'conversationId')
    ..aOM<$0.ConversationBrief>(5, _omitFieldNames ? '' : 'conversation',
        subBuilder: $0.ConversationBrief.create)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  SendMessageResp clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  SendMessageResp copyWith(void Function(SendMessageResp) updates) =>
      super.copyWith((message) => updates(message as SendMessageResp))
          as SendMessageResp;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static SendMessageResp create() => SendMessageResp._();
  @$core.override
  SendMessageResp createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static SendMessageResp getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<SendMessageResp>(create);
  static SendMessageResp? _defaultInstance;

  @$pb.TagNumber(1)
  $fixnum.Int64 get msgId => $_getI64(0);
  @$pb.TagNumber(1)
  set msgId($fixnum.Int64 value) => $_setInt64(0, value);
  @$pb.TagNumber(1)
  $core.bool hasMsgId() => $_has(0);
  @$pb.TagNumber(1)
  void clearMsgId() => $_clearField(1);

  @$pb.TagNumber(2)
  $fixnum.Int64 get serverTs => $_getI64(1);
  @$pb.TagNumber(2)
  set serverTs($fixnum.Int64 value) => $_setInt64(1, value);
  @$pb.TagNumber(2)
  $core.bool hasServerTs() => $_has(1);
  @$pb.TagNumber(2)
  void clearServerTs() => $_clearField(2);

  @$pb.TagNumber(3)
  $fixnum.Int64 get seq => $_getI64(2);
  @$pb.TagNumber(3)
  set seq($fixnum.Int64 value) => $_setInt64(2, value);
  @$pb.TagNumber(3)
  $core.bool hasSeq() => $_has(2);
  @$pb.TagNumber(3)
  void clearSeq() => $_clearField(3);

  /// 实际使用的会话 ID。
  /// 懒加载场景：填入 createPrivateConversation 实际生成的 convId
  /// 已有会话场景：与请求的 conversation_id 一致
  @$pb.TagNumber(4)
  $core.String get conversationId => $_getSZ(3);
  @$pb.TagNumber(4)
  set conversationId($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasConversationId() => $_has(3);
  @$pb.TagNumber(4)
  void clearConversationId() => $_clearField(4);

  /// 懒加载新建/恢复的会话元信息（仅懒加载场景填）。
  /// 用 optional 显式声明，使客户端能通过 hasConversation() 区分"懒加载触发了" vs "已有会话"。
  /// proto3 默认 singular message 字段无 has 字段，会让客户端无法判别。
  ///
  /// ## 客户端 name 字段补全（2026-07 改造说明）
  ///
  /// 懒加载私聊场景下 `conversation.name` 为空字符串（私聊会话表上不存 name，由对方用户信息决定）。
  /// 客户端拿到 `resp.conversation` 后若 `name.isEmpty()`，应：
  /// 1. 从 `resp.conversation_id` 解析出对方 UID（私聊 convId 格式：`private:<smaller>:<larger>`）
  /// 2. 调 `user/batchGet`（BatchIdRequest{uids:[对方UID]}）→ BatchGetUserResp{users:[UserBrief]}
  /// 3. 用 `users[0].display_name` 补全本地会话缓存的 name
  ///
  /// 为什么不服务端直接带 name：MessageService 不依赖 userDao（避免跨包访问 + 依赖面增加）。
  /// 群聊懒加载走 conversation_id 路由，name 由 entity.name 提供，无需客户端补全。
  @$pb.TagNumber(5)
  $0.ConversationBrief get conversation => $_getN(4);
  @$pb.TagNumber(5)
  set conversation($0.ConversationBrief value) => $_setField(5, value);
  @$pb.TagNumber(5)
  $core.bool hasConversation() => $_has(4);
  @$pb.TagNumber(5)
  void clearConversation() => $_clearField(5);
  @$pb.TagNumber(5)
  $0.ConversationBrief ensureConversation() => $_ensure(4);
}

const $core.bool _omitFieldNames =
    $core.bool.fromEnvironment('protobuf.omit_field_names');
const $core.bool _omitMessageNames =
    $core.bool.fromEnvironment('protobuf.omit_message_names');
