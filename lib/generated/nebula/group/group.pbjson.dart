// This is a generated file - do not edit.
//
// Generated from nebula/group/group.proto.

// @dart = 3.3

// ignore_for_file: annotate_overrides, camel_case_types, comment_references
// ignore_for_file: constant_identifier_names
// ignore_for_file: curly_braces_in_flow_control_structures
// ignore_for_file: deprecated_member_use_from_same_package, library_prefixes
// ignore_for_file: non_constant_identifier_names, prefer_relative_imports
// ignore_for_file: unused_import

import 'dart:convert' as $convert;
import 'dart:core' as $core;
import 'dart:typed_data' as $typed_data;

@$core.Deprecated('Use groupMemberRoleDescriptor instead')
const GroupMemberRole$json = {
  '1': 'GroupMemberRole',
  '2': [
    {'1': 'GROUP_MEMBER_ROLE_UNKNOWN', '2': 0},
    {'1': 'OWNER', '2': 1},
    {'1': 'ADMIN', '2': 2},
    {'1': 'MEMBER', '2': 3},
  ],
};

/// Descriptor for `GroupMemberRole`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List groupMemberRoleDescriptor = $convert.base64Decode(
    'Cg9Hcm91cE1lbWJlclJvbGUSHQoZR1JPVVBfTUVNQkVSX1JPTEVfVU5LTk9XThAAEgkKBU9XTk'
    'VSEAESCQoFQURNSU4QAhIKCgZNRU1CRVIQAw==');

@$core.Deprecated('Use groupMemberDescriptor instead')
const GroupMember$json = {
  '1': 'GroupMember',
  '2': [
    {'1': 'uid', '3': 1, '4': 1, '5': 3, '10': 'uid'},
    {'1': 'username', '3': 2, '4': 1, '5': 9, '10': 'username'},
    {'1': 'display_name', '3': 3, '4': 1, '5': 9, '10': 'displayName'},
    {'1': 'avatar_url', '3': 4, '4': 1, '5': 9, '10': 'avatarUrl'},
    {
      '1': 'role',
      '3': 5,
      '4': 1,
      '5': 14,
      '6': '.com.nebula.chat.group.GroupMemberRole',
      '10': 'role'
    },
    {'1': 'joined_at', '3': 6, '4': 1, '5': 3, '10': 'joinedAt'},
  ],
};

/// Descriptor for `GroupMember`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List groupMemberDescriptor = $convert.base64Decode(
    'CgtHcm91cE1lbWJlchIQCgN1aWQYASABKANSA3VpZBIaCgh1c2VybmFtZRgCIAEoCVIIdXNlcm'
    '5hbWUSIQoMZGlzcGxheV9uYW1lGAMgASgJUgtkaXNwbGF5TmFtZRIdCgphdmF0YXJfdXJsGAQg'
    'ASgJUglhdmF0YXJVcmwSOgoEcm9sZRgFIAEoDjImLmNvbS5uZWJ1bGEuY2hhdC5ncm91cC5Hcm'
    '91cE1lbWJlclJvbGVSBHJvbGUSGwoJam9pbmVkX2F0GAYgASgDUghqb2luZWRBdA==');
