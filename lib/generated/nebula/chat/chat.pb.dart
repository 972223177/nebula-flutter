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

import '../message_type.pbenum.dart' as $0;

export 'package:protobuf/protobuf.dart' show GeneratedMessageGenericExtensions;

/// ---- chat/send ----
/// 发送消息请求
class SendMessageReq extends $pb.GeneratedMessage {
  factory SendMessageReq({
    $core.String? conversationId,
    $0.ChatContentType? messageType,
    $core.String? content,
    $core.List<$core.int>? payload,
    $fixnum.Int64? clientTs,
    $core.String? clientMessageId,
  }) {
    final result = create();
    if (conversationId != null) result.conversationId = conversationId;
    if (messageType != null) result.messageType = messageType;
    if (content != null) result.content = content;
    if (payload != null) result.payload = payload;
    if (clientTs != null) result.clientTs = clientTs;
    if (clientMessageId != null) result.clientMessageId = clientMessageId;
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
    ..aE<$0.ChatContentType>(2, _omitFieldNames ? '' : 'messageType',
        enumValues: $0.ChatContentType.values)
    ..aOS(3, _omitFieldNames ? '' : 'content')
    ..a<$core.List<$core.int>>(
        4, _omitFieldNames ? '' : 'payload', $pb.PbFieldType.OY)
    ..aInt64(5, _omitFieldNames ? '' : 'clientTs')
    ..aOS(6, _omitFieldNames ? '' : 'clientMessageId')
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
  $0.ChatContentType get messageType => $_getN(1);
  @$pb.TagNumber(2)
  set messageType($0.ChatContentType value) => $_setField(2, value);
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
}

/// 发送消息响应
class SendMessageResp extends $pb.GeneratedMessage {
  factory SendMessageResp({
    $fixnum.Int64? msgId,
    $fixnum.Int64? serverTs,
    $fixnum.Int64? seq,
  }) {
    final result = create();
    if (msgId != null) result.msgId = msgId;
    if (serverTs != null) result.serverTs = serverTs;
    if (seq != null) result.seq = seq;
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
}

const $core.bool _omitFieldNames =
    $core.bool.fromEnvironment('protobuf.omit_field_names');
const $core.bool _omitMessageNames =
    $core.bool.fromEnvironment('protobuf.omit_message_names');
