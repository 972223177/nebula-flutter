// This is a generated file - do not edit.
//
// Generated from nebula/envelope.proto.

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

@$core.Deprecated('Use directionDescriptor instead')
const Direction$json = {
  '1': 'Direction',
  '2': [
    {'1': 'DIRECTION_UNSPECIFIED', '2': 0},
    {'1': 'REQUEST', '2': 1},
    {'1': 'RESPONSE', '2': 2},
    {'1': 'PUSH', '2': 3},
    {'1': 'PING', '2': 4},
    {'1': 'PONG', '2': 5},
  ],
};

/// Descriptor for `Direction`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List directionDescriptor = $convert.base64Decode(
    'CglEaXJlY3Rpb24SGQoVRElSRUNUSU9OX1VOU1BFQ0lGSUVEEAASCwoHUkVRVUVTVBABEgwKCF'
    'JFU1BPTlNFEAISCAoEUFVTSBADEggKBFBJTkcQBBIICgRQT05HEAU=');

@$core.Deprecated('Use envelopeDescriptor instead')
const Envelope$json = {
  '1': 'Envelope',
  '2': [
    {
      '1': 'direction',
      '3': 1,
      '4': 1,
      '5': 14,
      '6': '.com.nebula.chat.Direction',
      '10': 'direction'
    },
    {'1': 'request_id', '3': 2, '4': 1, '5': 9, '10': 'requestId'},
    {'1': 'protocol_version', '3': 3, '4': 1, '5': 5, '10': 'protocolVersion'},
    {
      '1': 'request',
      '3': 10,
      '4': 1,
      '5': 11,
      '6': '.com.nebula.chat.Request',
      '9': 0,
      '10': 'request'
    },
    {
      '1': 'response',
      '3': 11,
      '4': 1,
      '5': 11,
      '6': '.com.nebula.chat.Response',
      '9': 0,
      '10': 'response'
    },
    {
      '1': 'message',
      '3': 12,
      '4': 1,
      '5': 11,
      '6': '.com.nebula.chat.Message',
      '9': 0,
      '10': 'message'
    },
  ],
  '8': [
    {'1': 'payload'},
  ],
};

/// Descriptor for `Envelope`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List envelopeDescriptor = $convert.base64Decode(
    'CghFbnZlbG9wZRI4CglkaXJlY3Rpb24YASABKA4yGi5jb20ubmVidWxhLmNoYXQuRGlyZWN0aW'
    '9uUglkaXJlY3Rpb24SHQoKcmVxdWVzdF9pZBgCIAEoCVIJcmVxdWVzdElkEikKEHByb3RvY29s'
    'X3ZlcnNpb24YAyABKAVSD3Byb3RvY29sVmVyc2lvbhI0CgdyZXF1ZXN0GAogASgLMhguY29tLm'
    '5lYnVsYS5jaGF0LlJlcXVlc3RIAFIHcmVxdWVzdBI3CghyZXNwb25zZRgLIAEoCzIZLmNvbS5u'
    'ZWJ1bGEuY2hhdC5SZXNwb25zZUgAUghyZXNwb25zZRI0CgdtZXNzYWdlGAwgASgLMhguY29tLm'
    '5lYnVsYS5jaGF0Lk1lc3NhZ2VIAFIHbWVzc2FnZUIJCgdwYXlsb2Fk');

@$core.Deprecated('Use requestDescriptor instead')
const Request$json = {
  '1': 'Request',
  '2': [
    {'1': 'method', '3': 1, '4': 1, '5': 9, '10': 'method'},
    {'1': 'params', '3': 2, '4': 1, '5': 12, '10': 'params'},
    {
      '1': 'metadata',
      '3': 3,
      '4': 3,
      '5': 11,
      '6': '.com.nebula.chat.Request.MetadataEntry',
      '10': 'metadata'
    },
  ],
  '3': [Request_MetadataEntry$json],
};

@$core.Deprecated('Use requestDescriptor instead')
const Request_MetadataEntry$json = {
  '1': 'MetadataEntry',
  '2': [
    {'1': 'key', '3': 1, '4': 1, '5': 9, '10': 'key'},
    {'1': 'value', '3': 2, '4': 1, '5': 9, '10': 'value'},
  ],
  '7': {'7': true},
};

/// Descriptor for `Request`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List requestDescriptor = $convert.base64Decode(
    'CgdSZXF1ZXN0EhYKBm1ldGhvZBgBIAEoCVIGbWV0aG9kEhYKBnBhcmFtcxgCIAEoDFIGcGFyYW'
    '1zEkIKCG1ldGFkYXRhGAMgAygLMiYuY29tLm5lYnVsYS5jaGF0LlJlcXVlc3QuTWV0YWRhdGFF'
    'bnRyeVIIbWV0YWRhdGEaOwoNTWV0YWRhdGFFbnRyeRIQCgNrZXkYASABKAlSA2tleRIUCgV2YW'
    'x1ZRgCIAEoCVIFdmFsdWU6AjgB');

@$core.Deprecated('Use responseDescriptor instead')
const Response$json = {
  '1': 'Response',
  '2': [
    {'1': 'code', '3': 1, '4': 1, '5': 5, '10': 'code'},
    {'1': 'msg', '3': 2, '4': 1, '5': 9, '10': 'msg'},
    {'1': 'method', '3': 3, '4': 1, '5': 9, '10': 'method'},
    {'1': 'result', '3': 4, '4': 1, '5': 12, '10': 'result'},
  ],
};

/// Descriptor for `Response`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List responseDescriptor = $convert.base64Decode(
    'CghSZXNwb25zZRISCgRjb2RlGAEgASgFUgRjb2RlEhAKA21zZxgCIAEoCVIDbXNnEhYKBm1ldG'
    'hvZBgDIAEoCVIGbWV0aG9kEhYKBnJlc3VsdBgEIAEoDFIGcmVzdWx0');

@$core.Deprecated('Use messageDescriptor instead')
const Message$json = {
  '1': 'Message',
  '2': [
    {
      '1': 'eventType',
      '3': 1,
      '4': 1,
      '5': 14,
      '6': '.com.nebula.chat.PushEventType',
      '10': 'eventType'
    },
    {'1': 'content', '3': 2, '4': 1, '5': 9, '10': 'content'},
    {'1': 'payload', '3': 3, '4': 1, '5': 12, '10': 'payload'},
  ],
};

/// Descriptor for `Message`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List messageDescriptor = $convert.base64Decode(
    'CgdNZXNzYWdlEjwKCWV2ZW50VHlwZRgBIAEoDjIeLmNvbS5uZWJ1bGEuY2hhdC5QdXNoRXZlbn'
    'RUeXBlUglldmVudFR5cGUSGAoHY29udGVudBgCIAEoCVIHY29udGVudBIYCgdwYXlsb2FkGAMg'
    'ASgMUgdwYXlsb2Fk');
