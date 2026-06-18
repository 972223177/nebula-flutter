// This is a generated file - do not edit.
//
// Generated from nebula/auth/auth.proto.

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

@$core.Deprecated('Use sessionInfoDescriptor instead')
const SessionInfo$json = {
  '1': 'SessionInfo',
  '2': [
    {'1': 'uid', '3': 1, '4': 1, '5': 3, '10': 'uid'},
    {
      '1': 'device_type',
      '3': 2,
      '4': 1,
      '5': 14,
      '6': '.com.nebula.chat.common.DeviceType',
      '10': 'deviceType'
    },
    {'1': 'login_at', '3': 3, '4': 1, '5': 3, '10': 'loginAt'},
  ],
};

/// Descriptor for `SessionInfo`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List sessionInfoDescriptor = $convert.base64Decode(
    'CgtTZXNzaW9uSW5mbxIQCgN1aWQYASABKANSA3VpZBJDCgtkZXZpY2VfdHlwZRgCIAEoDjIiLm'
    'NvbS5uZWJ1bGEuY2hhdC5jb21tb24uRGV2aWNlVHlwZVIKZGV2aWNlVHlwZRIZCghsb2dpbl9h'
    'dBgDIAEoA1IHbG9naW5BdA==');
