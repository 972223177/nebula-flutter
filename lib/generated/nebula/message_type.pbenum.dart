// This is a generated file - do not edit.
//
// Generated from nebula/message_type.proto.

// @dart = 3.3

// ignore_for_file: annotate_overrides, camel_case_types, comment_references
// ignore_for_file: constant_identifier_names
// ignore_for_file: curly_braces_in_flow_control_structures
// ignore_for_file: deprecated_member_use_from_same_package, library_prefixes
// ignore_for_file: non_constant_identifier_names, prefer_relative_imports

import 'dart:core' as $core;

import 'package:protobuf/protobuf.dart' as $pb;

/// 聊天消息内容类型：描述 ChatMessage 正文的格式
class ChatContentType extends $pb.ProtobufEnum {
  static const ChatContentType TEXT =
      ChatContentType._(0, _omitEnumNames ? '' : 'TEXT');
  static const ChatContentType TEXT_AND_IMAGE =
      ChatContentType._(1, _omitEnumNames ? '' : 'TEXT_AND_IMAGE');

  static const $core.List<ChatContentType> values = <ChatContentType>[
    TEXT,
    TEXT_AND_IMAGE,
  ];

  static final $core.List<ChatContentType?> _byValue =
      $pb.ProtobufEnum.$_initByValueList(values, 1);
  static ChatContentType? valueOf($core.int value) =>
      value < 0 || value >= _byValue.length ? null : _byValue[value];

  const ChatContentType._(super.value, super.name);
}

/// 服务端推送事件类型：描述 envelope.Message 中 payload 的结构
class PushEventType extends $pb.ProtobufEnum {
  static const PushEventType PUSH_EVENT_UNSPECIFIED =
      PushEventType._(0, _omitEnumNames ? '' : 'PUSH_EVENT_UNSPECIFIED');
  static const PushEventType CHAT_MESSAGE =
      PushEventType._(1, _omitEnumNames ? '' : 'CHAT_MESSAGE');
  static const PushEventType FRIEND_REQUEST =
      PushEventType._(2, _omitEnumNames ? '' : 'FRIEND_REQUEST');
  static const PushEventType FRIEND_ACCEPTED =
      PushEventType._(3, _omitEnumNames ? '' : 'FRIEND_ACCEPTED');
  static const PushEventType LOGOUT =
      PushEventType._(4, _omitEnumNames ? '' : 'LOGOUT');
  static const PushEventType GROUP_CREATED =
      PushEventType._(5, _omitEnumNames ? '' : 'GROUP_CREATED');
  static const PushEventType GROUP_INVITED =
      PushEventType._(6, _omitEnumNames ? '' : 'GROUP_INVITED');
  static const PushEventType GROUP_DISSOLVED =
      PushEventType._(7, _omitEnumNames ? '' : 'GROUP_DISSOLVED');
  static const PushEventType GROUP_UPDATED =
      PushEventType._(8, _omitEnumNames ? '' : 'GROUP_UPDATED');
  static const PushEventType MEMBER_JOINED =
      PushEventType._(9, _omitEnumNames ? '' : 'MEMBER_JOINED');
  static const PushEventType MEMBER_LEFT =
      PushEventType._(10, _omitEnumNames ? '' : 'MEMBER_LEFT');
  static const PushEventType MEMBER_KICKED =
      PushEventType._(11, _omitEnumNames ? '' : 'MEMBER_KICKED');
  static const PushEventType READ_RECEIPT =
      PushEventType._(12, _omitEnumNames ? '' : 'READ_RECEIPT');
  static const PushEventType DELIVERY_ACK =
      PushEventType._(13, _omitEnumNames ? '' : 'DELIVERY_ACK');
  static const PushEventType STATUS_CHANGED =
      PushEventType._(14, _omitEnumNames ? '' : 'STATUS_CHANGED');
  static const PushEventType DISCONNECT =
      PushEventType._(15, _omitEnumNames ? '' : 'DISCONNECT');
  static const PushEventType SENSITIVE_WORD_UPDATED =
      PushEventType._(16, _omitEnumNames ? '' : 'SENSITIVE_WORD_UPDATED');

  static const $core.List<PushEventType> values = <PushEventType>[
    PUSH_EVENT_UNSPECIFIED,
    CHAT_MESSAGE,
    FRIEND_REQUEST,
    FRIEND_ACCEPTED,
    LOGOUT,
    GROUP_CREATED,
    GROUP_INVITED,
    GROUP_DISSOLVED,
    GROUP_UPDATED,
    MEMBER_JOINED,
    MEMBER_LEFT,
    MEMBER_KICKED,
    READ_RECEIPT,
    DELIVERY_ACK,
    STATUS_CHANGED,
    DISCONNECT,
    SENSITIVE_WORD_UPDATED,
  ];

  static final $core.List<PushEventType?> _byValue =
      $pb.ProtobufEnum.$_initByValueList(values, 16);
  static PushEventType? valueOf($core.int value) =>
      value < 0 || value >= _byValue.length ? null : _byValue[value];

  const PushEventType._(super.value, super.name);
}

const $core.bool _omitEnumNames =
    $core.bool.fromEnvironment('protobuf.omit_enum_names');
