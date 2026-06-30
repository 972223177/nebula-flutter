// This is a generated file - do not edit.
//
// Generated from nebula/friend/friend.proto.

// @dart = 3.3

// ignore_for_file: annotate_overrides, camel_case_types, comment_references
// ignore_for_file: constant_identifier_names
// ignore_for_file: curly_braces_in_flow_control_structures
// ignore_for_file: deprecated_member_use_from_same_package, library_prefixes
// ignore_for_file: non_constant_identifier_names, prefer_relative_imports

import 'dart:core' as $core;

import 'package:protobuf/protobuf.dart' as $pb;

/// 关系状态枚举
class FriendRelationStatus extends $pb.ProtobufEnum {
  static const FriendRelationStatus FRIEND =
      FriendRelationStatus._(0, _omitEnumNames ? '' : 'FRIEND');
  static const FriendRelationStatus PENDING_SENT =
      FriendRelationStatus._(1, _omitEnumNames ? '' : 'PENDING_SENT');
  static const FriendRelationStatus PENDING_RECEIVED =
      FriendRelationStatus._(2, _omitEnumNames ? '' : 'PENDING_RECEIVED');
  static const FriendRelationStatus REJECTED =
      FriendRelationStatus._(3, _omitEnumNames ? '' : 'REJECTED');
  static const FriendRelationStatus NONE =
      FriendRelationStatus._(4, _omitEnumNames ? '' : 'NONE');

  static const $core.List<FriendRelationStatus> values = <FriendRelationStatus>[
    FRIEND,
    PENDING_SENT,
    PENDING_RECEIVED,
    REJECTED,
    NONE,
  ];

  static final $core.List<FriendRelationStatus?> _byValue =
      $pb.ProtobufEnum.$_initByValueList(values, 4);
  static FriendRelationStatus? valueOf($core.int value) =>
      value < 0 || value >= _byValue.length ? null : _byValue[value];

  const FriendRelationStatus._(super.value, super.name);
}

const $core.bool _omitEnumNames =
    $core.bool.fromEnvironment('protobuf.omit_enum_names');
