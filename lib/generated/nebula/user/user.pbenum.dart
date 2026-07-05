// This is a generated file - do not edit.
//
// Generated from nebula/user/user.proto.

// @dart = 3.3

// ignore_for_file: annotate_overrides, camel_case_types, comment_references
// ignore_for_file: constant_identifier_names
// ignore_for_file: curly_braces_in_flow_control_structures
// ignore_for_file: deprecated_member_use_from_same_package, library_prefixes
// ignore_for_file: non_constant_identifier_names, prefer_relative_imports

import 'dart:core' as $core;

import 'package:protobuf/protobuf.dart' as $pb;

/// ---- friendApproval 枚举 ----
/// 好友申请通过模式：控制他人向当前用户发起好友申请时的处理策略
class FriendApprovalMode extends $pb.ProtobufEnum {
  static const FriendApprovalMode WAIT_APPROVAL =
      FriendApprovalMode._(0, _omitEnumNames ? '' : 'WAIT_APPROVAL');
  static const FriendApprovalMode AUTO_ACCEPT =
      FriendApprovalMode._(1, _omitEnumNames ? '' : 'AUTO_ACCEPT');
  static const FriendApprovalMode AUTO_REJECT =
      FriendApprovalMode._(2, _omitEnumNames ? '' : 'AUTO_REJECT');

  static const $core.List<FriendApprovalMode> values = <FriendApprovalMode>[
    WAIT_APPROVAL,
    AUTO_ACCEPT,
    AUTO_REJECT,
  ];

  static final $core.List<FriendApprovalMode?> _byValue =
      $pb.ProtobufEnum.$_initByValueList(values, 2);
  static FriendApprovalMode? valueOf($core.int value) =>
      value < 0 || value >= _byValue.length ? null : _byValue[value];

  const FriendApprovalMode._(super.value, super.name);
}

const $core.bool _omitEnumNames =
    $core.bool.fromEnvironment('protobuf.omit_enum_names');
