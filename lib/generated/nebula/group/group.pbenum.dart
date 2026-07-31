// This is a generated file - do not edit.
//
// Generated from nebula/group/group.proto.

// @dart = 3.3

// ignore_for_file: annotate_overrides, camel_case_types, comment_references
// ignore_for_file: constant_identifier_names
// ignore_for_file: curly_braces_in_flow_control_structures
// ignore_for_file: deprecated_member_use_from_same_package, library_prefixes
// ignore_for_file: non_constant_identifier_names, prefer_relative_imports

import 'dart:core' as $core;

import 'package:protobuf/protobuf.dart' as $pb;

/// 群成员角色（封闭集合，权限裁决唯一源，禁止用 string 表达避免拼写漂移）。
class GroupMemberRole extends $pb.ProtobufEnum {
  static const GroupMemberRole GROUP_MEMBER_ROLE_UNKNOWN =
      GroupMemberRole._(0, _omitEnumNames ? '' : 'GROUP_MEMBER_ROLE_UNKNOWN');
  static const GroupMemberRole OWNER =
      GroupMemberRole._(1, _omitEnumNames ? '' : 'OWNER');
  static const GroupMemberRole ADMIN =
      GroupMemberRole._(2, _omitEnumNames ? '' : 'ADMIN');
  static const GroupMemberRole MEMBER =
      GroupMemberRole._(3, _omitEnumNames ? '' : 'MEMBER');

  static const $core.List<GroupMemberRole> values = <GroupMemberRole>[
    GROUP_MEMBER_ROLE_UNKNOWN,
    OWNER,
    ADMIN,
    MEMBER,
  ];

  static final $core.List<GroupMemberRole?> _byValue =
      $pb.ProtobufEnum.$_initByValueList(values, 3);
  static GroupMemberRole? valueOf($core.int value) =>
      value < 0 || value >= _byValue.length ? null : _byValue[value];

  const GroupMemberRole._(super.value, super.name);
}

const $core.bool _omitEnumNames =
    $core.bool.fromEnvironment('protobuf.omit_enum_names');
