// This is a generated file - do not edit.
//
// Generated from nebula/sensitiveword/sensitive_word.proto.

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

@$core.Deprecated('Use sensitiveWordDownloadReqDescriptor instead')
const SensitiveWordDownloadReq$json = {
  '1': 'SensitiveWordDownloadReq',
  '2': [
    {'1': 'offset', '3': 1, '4': 1, '5': 5, '10': 'offset'},
    {'1': 'limit', '3': 2, '4': 1, '5': 5, '10': 'limit'},
  ],
};

/// Descriptor for `SensitiveWordDownloadReq`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List sensitiveWordDownloadReqDescriptor =
    $convert.base64Decode(
        'ChhTZW5zaXRpdmVXb3JkRG93bmxvYWRSZXESFgoGb2Zmc2V0GAEgASgFUgZvZmZzZXQSFAoFbG'
        'ltaXQYAiABKAVSBWxpbWl0');

@$core.Deprecated('Use sensitiveWordDownloadRespDescriptor instead')
const SensitiveWordDownloadResp$json = {
  '1': 'SensitiveWordDownloadResp',
  '2': [
    {'1': 'words', '3': 1, '4': 3, '5': 9, '10': 'words'},
    {'1': 'total', '3': 2, '4': 1, '5': 5, '10': 'total'},
    {'1': 'version', '3': 3, '4': 1, '5': 9, '10': 'version'},
    {'1': 'has_more', '3': 4, '4': 1, '5': 8, '10': 'hasMore'},
  ],
};

/// Descriptor for `SensitiveWordDownloadResp`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List sensitiveWordDownloadRespDescriptor = $convert.base64Decode(
    'ChlTZW5zaXRpdmVXb3JkRG93bmxvYWRSZXNwEhQKBXdvcmRzGAEgAygJUgV3b3JkcxIUCgV0b3'
    'RhbBgCIAEoBVIFdG90YWwSGAoHdmVyc2lvbhgDIAEoCVIHdmVyc2lvbhIZCghoYXNfbW9yZRgE'
    'IAEoCFIHaGFzTW9yZQ==');

@$core.Deprecated('Use sensitiveWordReloadReqDescriptor instead')
const SensitiveWordReloadReq$json = {
  '1': 'SensitiveWordReloadReq',
};

/// Descriptor for `SensitiveWordReloadReq`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List sensitiveWordReloadReqDescriptor =
    $convert.base64Decode('ChZTZW5zaXRpdmVXb3JkUmVsb2FkUmVx');

@$core.Deprecated('Use sensitiveWordReloadRespDescriptor instead')
const SensitiveWordReloadResp$json = {
  '1': 'SensitiveWordReloadResp',
  '2': [
    {'1': 'success', '3': 1, '4': 1, '5': 8, '10': 'success'},
    {'1': 'word_count', '3': 2, '4': 1, '5': 5, '10': 'wordCount'},
    {'1': 'version', '3': 3, '4': 1, '5': 9, '10': 'version'},
    {'1': 'reloaded_at', '3': 4, '4': 1, '5': 3, '10': 'reloadedAt'},
  ],
};

/// Descriptor for `SensitiveWordReloadResp`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List sensitiveWordReloadRespDescriptor = $convert.base64Decode(
    'ChdTZW5zaXRpdmVXb3JkUmVsb2FkUmVzcBIYCgdzdWNjZXNzGAEgASgIUgdzdWNjZXNzEh0KCn'
    'dvcmRfY291bnQYAiABKAVSCXdvcmRDb3VudBIYCgd2ZXJzaW9uGAMgASgJUgd2ZXJzaW9uEh8K'
    'C3JlbG9hZGVkX2F0GAQgASgDUgpyZWxvYWRlZEF0');

@$core.Deprecated('Use sensitiveWordUpdatedPayloadDescriptor instead')
const SensitiveWordUpdatedPayload$json = {
  '1': 'SensitiveWordUpdatedPayload',
  '2': [
    {'1': 'version', '3': 1, '4': 1, '5': 9, '10': 'version'},
    {'1': 'word_count', '3': 2, '4': 1, '5': 5, '10': 'wordCount'},
    {'1': 'updated_at', '3': 3, '4': 1, '5': 3, '10': 'updatedAt'},
  ],
};

/// Descriptor for `SensitiveWordUpdatedPayload`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List sensitiveWordUpdatedPayloadDescriptor =
    $convert.base64Decode(
        'ChtTZW5zaXRpdmVXb3JkVXBkYXRlZFBheWxvYWQSGAoHdmVyc2lvbhgBIAEoCVIHdmVyc2lvbh'
        'IdCgp3b3JkX2NvdW50GAIgASgFUgl3b3JkQ291bnQSHQoKdXBkYXRlZF9hdBgDIAEoA1IJdXBk'
        'YXRlZEF0');
