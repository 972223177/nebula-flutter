// This is a generated file - do not edit.
//
// Generated from nebula/admin.proto.

// @dart = 3.3

// ignore_for_file: annotate_overrides, camel_case_types, comment_references
// ignore_for_file: constant_identifier_names
// ignore_for_file: curly_braces_in_flow_control_structures
// ignore_for_file: deprecated_member_use_from_same_package, library_prefixes
// ignore_for_file: non_constant_identifier_names, prefer_relative_imports

import 'dart:core' as $core;

import 'package:protobuf/protobuf.dart' as $pb;

/// 死信状态（封闭集合，审批/查询唯一裁决源，禁止用 string 表达避免拼写漂移）。
class DeadLetterStatus extends $pb.ProtobufEnum {
  static const DeadLetterStatus DEAD_LETTER_STATUS_UNKNOWN =
      DeadLetterStatus._(0, _omitEnumNames ? '' : 'DEAD_LETTER_STATUS_UNKNOWN');
  static const DeadLetterStatus PENDING =
      DeadLetterStatus._(1, _omitEnumNames ? '' : 'PENDING');
  static const DeadLetterStatus RETRYING =
      DeadLetterStatus._(2, _omitEnumNames ? '' : 'RETRYING');
  static const DeadLetterStatus PERMANENT_FAILED =
      DeadLetterStatus._(3, _omitEnumNames ? '' : 'PERMANENT_FAILED');
  static const DeadLetterStatus RETRY_SUCCESS =
      DeadLetterStatus._(4, _omitEnumNames ? '' : 'RETRY_SUCCESS');

  static const $core.List<DeadLetterStatus> values = <DeadLetterStatus>[
    DEAD_LETTER_STATUS_UNKNOWN,
    PENDING,
    RETRYING,
    PERMANENT_FAILED,
    RETRY_SUCCESS,
  ];

  static final $core.List<DeadLetterStatus?> _byValue =
      $pb.ProtobufEnum.$_initByValueList(values, 4);
  static DeadLetterStatus? valueOf($core.int value) =>
      value < 0 || value >= _byValue.length ? null : _byValue[value];

  const DeadLetterStatus._(super.value, super.name);
}

const $core.bool _omitEnumNames =
    $core.bool.fromEnvironment('protobuf.omit_enum_names');
