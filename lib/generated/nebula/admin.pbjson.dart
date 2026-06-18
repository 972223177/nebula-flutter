// This is a generated file - do not edit.
//
// Generated from nebula/admin.proto.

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

@$core.Deprecated('Use deadLetterQueryReqDescriptor instead')
const DeadLetterQueryReq$json = {
  '1': 'DeadLetterQueryReq',
  '2': [
    {'1': 'page', '3': 1, '4': 1, '5': 5, '10': 'page'},
    {'1': 'page_size', '3': 2, '4': 1, '5': 5, '10': 'pageSize'},
    {'1': 'status', '3': 3, '4': 1, '5': 9, '10': 'status'},
  ],
};

/// Descriptor for `DeadLetterQueryReq`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List deadLetterQueryReqDescriptor = $convert.base64Decode(
    'ChJEZWFkTGV0dGVyUXVlcnlSZXESEgoEcGFnZRgBIAEoBVIEcGFnZRIbCglwYWdlX3NpemUYAi'
    'ABKAVSCHBhZ2VTaXplEhYKBnN0YXR1cxgDIAEoCVIGc3RhdHVz');

@$core.Deprecated('Use deadLetterQueryRespDescriptor instead')
const DeadLetterQueryResp$json = {
  '1': 'DeadLetterQueryResp',
  '2': [
    {
      '1': 'items',
      '3': 1,
      '4': 3,
      '5': 11,
      '6': '.com.nebula.chat.admin.DeadLetterItem',
      '10': 'items'
    },
    {'1': 'total', '3': 2, '4': 1, '5': 5, '10': 'total'},
  ],
};

/// Descriptor for `DeadLetterQueryResp`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List deadLetterQueryRespDescriptor = $convert.base64Decode(
    'ChNEZWFkTGV0dGVyUXVlcnlSZXNwEjsKBWl0ZW1zGAEgAygLMiUuY29tLm5lYnVsYS5jaGF0Lm'
    'FkbWluLkRlYWRMZXR0ZXJJdGVtUgVpdGVtcxIUCgV0b3RhbBgCIAEoBVIFdG90YWw=');

@$core.Deprecated('Use deadLetterItemDescriptor instead')
const DeadLetterItem$json = {
  '1': 'DeadLetterItem',
  '2': [
    {'1': 'id', '3': 1, '4': 1, '5': 3, '10': 'id'},
    {'1': 'msg_id', '3': 2, '4': 1, '5': 3, '10': 'msgId'},
    {'1': 'conversation_id', '3': 3, '4': 1, '5': 9, '10': 'conversationId'},
    {'1': 'sender_uid', '3': 4, '4': 1, '5': 3, '10': 'senderUid'},
    {'1': 'fail_reason', '3': 5, '4': 1, '5': 9, '10': 'failReason'},
    {'1': 'fail_count', '3': 6, '4': 1, '5': 5, '10': 'failCount'},
    {'1': 'status', '3': 7, '4': 1, '5': 9, '10': 'status'},
    {'1': 'created_at', '3': 8, '4': 1, '5': 3, '10': 'createdAt'},
  ],
};

/// Descriptor for `DeadLetterItem`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List deadLetterItemDescriptor = $convert.base64Decode(
    'Cg5EZWFkTGV0dGVySXRlbRIOCgJpZBgBIAEoA1ICaWQSFQoGbXNnX2lkGAIgASgDUgVtc2dJZB'
    'InCg9jb252ZXJzYXRpb25faWQYAyABKAlSDmNvbnZlcnNhdGlvbklkEh0KCnNlbmRlcl91aWQY'
    'BCABKANSCXNlbmRlclVpZBIfCgtmYWlsX3JlYXNvbhgFIAEoCVIKZmFpbFJlYXNvbhIdCgpmYW'
    'lsX2NvdW50GAYgASgFUglmYWlsQ291bnQSFgoGc3RhdHVzGAcgASgJUgZzdGF0dXMSHQoKY3Jl'
    'YXRlZF9hdBgIIAEoA1IJY3JlYXRlZEF0');

@$core.Deprecated('Use retryDeadLetterReqDescriptor instead')
const RetryDeadLetterReq$json = {
  '1': 'RetryDeadLetterReq',
  '2': [
    {'1': 'dead_letter_id', '3': 1, '4': 1, '5': 3, '10': 'deadLetterId'},
  ],
};

/// Descriptor for `RetryDeadLetterReq`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List retryDeadLetterReqDescriptor = $convert.base64Decode(
    'ChJSZXRyeURlYWRMZXR0ZXJSZXESJAoOZGVhZF9sZXR0ZXJfaWQYASABKANSDGRlYWRMZXR0ZX'
    'JJZA==');

@$core.Deprecated('Use retryDeadLetterRespDescriptor instead')
const RetryDeadLetterResp$json = {
  '1': 'RetryDeadLetterResp',
  '2': [
    {'1': 'success', '3': 1, '4': 1, '5': 8, '10': 'success'},
  ],
};

/// Descriptor for `RetryDeadLetterResp`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List retryDeadLetterRespDescriptor =
    $convert.base64Decode(
        'ChNSZXRyeURlYWRMZXR0ZXJSZXNwEhgKB3N1Y2Nlc3MYASABKAhSB3N1Y2Nlc3M=');
