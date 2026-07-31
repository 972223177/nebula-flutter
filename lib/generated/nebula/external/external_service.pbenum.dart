// This is a generated file - do not edit.
//
// Generated from nebula/external/external_service.proto.

// @dart = 3.3

// ignore_for_file: annotate_overrides, camel_case_types, comment_references
// ignore_for_file: constant_identifier_names
// ignore_for_file: curly_braces_in_flow_control_structures
// ignore_for_file: deprecated_member_use_from_same_package, library_prefixes
// ignore_for_file: non_constant_identifier_names, prefer_relative_imports

import 'dart:core' as $core;

import 'package:protobuf/protobuf.dart' as $pb;

/// 服务风险等级，审批唯一裁决源（封闭集合，禁止用 string 表达，避免拼写漂移）。
class RiskLevel extends $pb.ProtobufEnum {
  static const RiskLevel RISK_LEVEL_UNKNOWN =
      RiskLevel._(0, _omitEnumNames ? '' : 'RISK_LEVEL_UNKNOWN');
  static const RiskLevel LOW = RiskLevel._(1, _omitEnumNames ? '' : 'LOW');
  static const RiskLevel MID = RiskLevel._(2, _omitEnumNames ? '' : 'MID');
  static const RiskLevel HIGH = RiskLevel._(3, _omitEnumNames ? '' : 'HIGH');

  static const $core.List<RiskLevel> values = <RiskLevel>[
    RISK_LEVEL_UNKNOWN,
    LOW,
    MID,
    HIGH,
  ];

  static final $core.List<RiskLevel?> _byValue =
      $pb.ProtobufEnum.$_initByValueList(values, 3);
  static RiskLevel? valueOf($core.int value) =>
      value < 0 || value >= _byValue.length ? null : _byValue[value];

  const RiskLevel._(super.value, super.name);
}

const $core.bool _omitEnumNames =
    $core.bool.fromEnvironment('protobuf.omit_enum_names');
