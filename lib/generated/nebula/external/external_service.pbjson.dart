// This is a generated file - do not edit.
//
// Generated from nebula/external/external_service.proto.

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

@$core.Deprecated('Use riskLevelDescriptor instead')
const RiskLevel$json = {
  '1': 'RiskLevel',
  '2': [
    {'1': 'RISK_LEVEL_UNKNOWN', '2': 0},
    {'1': 'LOW', '2': 1},
    {'1': 'MID', '2': 2},
    {'1': 'HIGH', '2': 3},
  ],
};

/// Descriptor for `RiskLevel`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List riskLevelDescriptor = $convert.base64Decode(
    'CglSaXNrTGV2ZWwSFgoSUklTS19MRVZFTF9VTktOT1dOEAASBwoDTE9XEAESBwoDTUlEEAISCA'
    'oESElHSBAD');

@$core.Deprecated('Use weatherResponseDescriptor instead')
const WeatherResponse$json = {
  '1': 'WeatherResponse',
  '2': [
    {'1': 'formatted', '3': 1, '4': 1, '5': 9, '10': 'formatted'},
  ],
};

/// Descriptor for `WeatherResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List weatherResponseDescriptor = $convert.base64Decode(
    'Cg9XZWF0aGVyUmVzcG9uc2USHAoJZm9ybWF0dGVkGAEgASgJUglmb3JtYXR0ZWQ=');

@$core.Deprecated('Use searchRequestDescriptor instead')
const SearchRequest$json = {
  '1': 'SearchRequest',
  '2': [
    {'1': 'query', '3': 1, '4': 1, '5': 9, '10': 'query'},
    {'1': 'max_results', '3': 2, '4': 1, '5': 5, '10': 'maxResults'},
    {'1': 'search_type', '3': 3, '4': 1, '5': 9, '10': 'searchType'},
  ],
};

/// Descriptor for `SearchRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List searchRequestDescriptor = $convert.base64Decode(
    'Cg1TZWFyY2hSZXF1ZXN0EhQKBXF1ZXJ5GAEgASgJUgVxdWVyeRIfCgttYXhfcmVzdWx0cxgCIA'
    'EoBVIKbWF4UmVzdWx0cxIfCgtzZWFyY2hfdHlwZRgDIAEoCVIKc2VhcmNoVHlwZQ==');

@$core.Deprecated('Use searchResultItemDescriptor instead')
const SearchResultItem$json = {
  '1': 'SearchResultItem',
  '2': [
    {'1': 'title', '3': 1, '4': 1, '5': 9, '10': 'title'},
    {'1': 'snippet', '3': 2, '4': 1, '5': 9, '10': 'snippet'},
    {'1': 'url', '3': 3, '4': 1, '5': 9, '10': 'url'},
  ],
};

/// Descriptor for `SearchResultItem`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List searchResultItemDescriptor = $convert.base64Decode(
    'ChBTZWFyY2hSZXN1bHRJdGVtEhQKBXRpdGxlGAEgASgJUgV0aXRsZRIYCgdzbmlwcGV0GAIgAS'
    'gJUgdzbmlwcGV0EhAKA3VybBgDIAEoCVIDdXJs');

@$core.Deprecated('Use searchResponseDescriptor instead')
const SearchResponse$json = {
  '1': 'SearchResponse',
  '2': [
    {'1': 'formatted', '3': 1, '4': 1, '5': 9, '10': 'formatted'},
    {
      '1': 'items',
      '3': 2,
      '4': 3,
      '5': 11,
      '6': '.com.nebula.chat.external.SearchResultItem',
      '10': 'items'
    },
  ],
};

/// Descriptor for `SearchResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List searchResponseDescriptor = $convert.base64Decode(
    'Cg5TZWFyY2hSZXNwb25zZRIcCglmb3JtYXR0ZWQYASABKAlSCWZvcm1hdHRlZBJACgVpdGVtcx'
    'gCIAMoCzIqLmNvbS5uZWJ1bGEuY2hhdC5leHRlcm5hbC5TZWFyY2hSZXN1bHRJdGVtUgVpdGVt'
    'cw==');

@$core.Deprecated('Use ipLocationResponseDescriptor instead')
const IpLocationResponse$json = {
  '1': 'IpLocationResponse',
  '2': [
    {'1': 'formatted', '3': 1, '4': 1, '5': 9, '10': 'formatted'},
    {'1': 'country', '3': 2, '4': 1, '5': 9, '10': 'country'},
    {'1': 'region', '3': 3, '4': 1, '5': 9, '10': 'region'},
    {'1': 'city', '3': 4, '4': 1, '5': 9, '10': 'city'},
    {'1': 'latitude', '3': 5, '4': 1, '5': 1, '10': 'latitude'},
    {'1': 'longitude', '3': 6, '4': 1, '5': 1, '10': 'longitude'},
    {'1': 'timezone', '3': 7, '4': 1, '5': 9, '10': 'timezone'},
    {'1': 'isp', '3': 8, '4': 1, '5': 9, '10': 'isp'},
  ],
};

/// Descriptor for `IpLocationResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List ipLocationResponseDescriptor = $convert.base64Decode(
    'ChJJcExvY2F0aW9uUmVzcG9uc2USHAoJZm9ybWF0dGVkGAEgASgJUglmb3JtYXR0ZWQSGAoHY2'
    '91bnRyeRgCIAEoCVIHY291bnRyeRIWCgZyZWdpb24YAyABKAlSBnJlZ2lvbhISCgRjaXR5GAQg'
    'ASgJUgRjaXR5EhoKCGxhdGl0dWRlGAUgASgBUghsYXRpdHVkZRIcCglsb25naXR1ZGUYBiABKA'
    'FSCWxvbmdpdHVkZRIaCgh0aW1lem9uZRgHIAEoCVIIdGltZXpvbmUSEAoDaXNwGAggASgJUgNp'
    'c3A=');

@$core.Deprecated('Use toolDescriptor instead')
const Tool$json = {
  '1': 'Tool',
  '2': [
    {'1': 'name', '3': 1, '4': 1, '5': 9, '10': 'name'},
    {'1': 'title', '3': 2, '4': 1, '5': 9, '10': 'title'},
    {'1': 'description', '3': 3, '4': 1, '5': 9, '10': 'description'},
    {'1': 'category', '3': 4, '4': 1, '5': 9, '10': 'category'},
    {'1': 'input_schema', '3': 5, '4': 1, '5': 9, '10': 'inputSchema'},
    {'1': 'output_schema', '3': 6, '4': 1, '5': 9, '10': 'outputSchema'},
    {
      '1': 'risk_level',
      '3': 7,
      '4': 1,
      '5': 14,
      '6': '.com.nebula.chat.external.RiskLevel',
      '10': 'riskLevel'
    },
    {'1': 'version', '3': 8, '4': 1, '5': 9, '10': 'version'},
    {
      '1': 'requires_user_consent',
      '3': 9,
      '4': 1,
      '5': 8,
      '10': 'requiresUserConsent'
    },
    {'1': 'display_name', '3': 10, '4': 1, '5': 9, '10': 'displayName'},
    {'1': 'annotations', '3': 11, '4': 1, '5': 9, '10': 'annotations'},
  ],
};

/// Descriptor for `Tool`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List toolDescriptor = $convert.base64Decode(
    'CgRUb29sEhIKBG5hbWUYASABKAlSBG5hbWUSFAoFdGl0bGUYAiABKAlSBXRpdGxlEiAKC2Rlc2'
    'NyaXB0aW9uGAMgASgJUgtkZXNjcmlwdGlvbhIaCghjYXRlZ29yeRgEIAEoCVIIY2F0ZWdvcnkS'
    'IQoMaW5wdXRfc2NoZW1hGAUgASgJUgtpbnB1dFNjaGVtYRIjCg1vdXRwdXRfc2NoZW1hGAYgAS'
    'gJUgxvdXRwdXRTY2hlbWESQgoKcmlza19sZXZlbBgHIAEoDjIjLmNvbS5uZWJ1bGEuY2hhdC5l'
    'eHRlcm5hbC5SaXNrTGV2ZWxSCXJpc2tMZXZlbBIYCgd2ZXJzaW9uGAggASgJUgd2ZXJzaW9uEj'
    'IKFXJlcXVpcmVzX3VzZXJfY29uc2VudBgJIAEoCFITcmVxdWlyZXNVc2VyQ29uc2VudBIhCgxk'
    'aXNwbGF5X25hbWUYCiABKAlSC2Rpc3BsYXlOYW1lEiAKC2Fubm90YXRpb25zGAsgASgJUgthbm'
    '5vdGF0aW9ucw==');

@$core.Deprecated('Use listToolsRequestDescriptor instead')
const ListToolsRequest$json = {
  '1': 'ListToolsRequest',
  '2': [
    {'1': 'category', '3': 1, '4': 1, '5': 9, '10': 'category'},
    {'1': 'only_available', '3': 2, '4': 1, '5': 8, '10': 'onlyAvailable'},
    {'1': 'names', '3': 3, '4': 3, '5': 9, '10': 'names'},
    {'1': 'search_keyword', '3': 4, '4': 1, '5': 9, '10': 'searchKeyword'},
  ],
};

/// Descriptor for `ListToolsRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List listToolsRequestDescriptor = $convert.base64Decode(
    'ChBMaXN0VG9vbHNSZXF1ZXN0EhoKCGNhdGVnb3J5GAEgASgJUghjYXRlZ29yeRIlCg5vbmx5X2'
    'F2YWlsYWJsZRgCIAEoCFINb25seUF2YWlsYWJsZRIUCgVuYW1lcxgDIAMoCVIFbmFtZXMSJQoO'
    'c2VhcmNoX2tleXdvcmQYBCABKAlSDXNlYXJjaEtleXdvcmQ=');

@$core.Deprecated('Use listToolsResultDescriptor instead')
const ListToolsResult$json = {
  '1': 'ListToolsResult',
  '2': [
    {
      '1': 'tools',
      '3': 1,
      '4': 3,
      '5': 11,
      '6': '.com.nebula.chat.external.Tool',
      '10': 'tools'
    },
    {'1': 'cache_ttl_seconds', '3': 2, '4': 1, '5': 3, '10': 'cacheTtlSeconds'},
    {'1': 'version_hash', '3': 3, '4': 1, '5': 9, '10': 'versionHash'},
    {'1': 'next_cursor', '3': 4, '4': 1, '5': 9, '10': 'nextCursor'},
  ],
};

/// Descriptor for `ListToolsResult`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List listToolsResultDescriptor = $convert.base64Decode(
    'Cg9MaXN0VG9vbHNSZXN1bHQSNAoFdG9vbHMYASADKAsyHi5jb20ubmVidWxhLmNoYXQuZXh0ZX'
    'JuYWwuVG9vbFIFdG9vbHMSKgoRY2FjaGVfdHRsX3NlY29uZHMYAiABKANSD2NhY2hlVHRsU2Vj'
    'b25kcxIhCgx2ZXJzaW9uX2hhc2gYAyABKAlSC3ZlcnNpb25IYXNoEh8KC25leHRfY3Vyc29yGA'
    'QgASgJUgpuZXh0Q3Vyc29y');

@$core.Deprecated('Use callToolRequestDescriptor instead')
const CallToolRequest$json = {
  '1': 'CallToolRequest',
  '2': [
    {'1': 'name', '3': 1, '4': 1, '5': 9, '10': 'name'},
    {'1': 'arguments', '3': 2, '4': 1, '5': 9, '10': 'arguments'},
  ],
};

/// Descriptor for `CallToolRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List callToolRequestDescriptor = $convert.base64Decode(
    'Cg9DYWxsVG9vbFJlcXVlc3QSEgoEbmFtZRgBIAEoCVIEbmFtZRIcCglhcmd1bWVudHMYAiABKA'
    'lSCWFyZ3VtZW50cw==');

@$core.Deprecated('Use callToolResultDescriptor instead')
const CallToolResult$json = {
  '1': 'CallToolResult',
  '2': [
    {'1': 'result_json', '3': 1, '4': 1, '5': 9, '10': 'resultJson'},
    {
      '1': 'param_issues',
      '3': 2,
      '4': 3,
      '5': 11,
      '6': '.com.nebula.chat.external.ParamIssue',
      '10': 'paramIssues'
    },
    {'1': 'is_error', '3': 3, '4': 1, '5': 8, '10': 'isError'},
    {
      '1': 'content',
      '3': 4,
      '4': 3,
      '5': 11,
      '6': '.com.nebula.chat.external.Content',
      '10': 'content'
    },
  ],
};

/// Descriptor for `CallToolResult`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List callToolResultDescriptor = $convert.base64Decode(
    'Cg5DYWxsVG9vbFJlc3VsdBIfCgtyZXN1bHRfanNvbhgBIAEoCVIKcmVzdWx0SnNvbhJHCgxwYX'
    'JhbV9pc3N1ZXMYAiADKAsyJC5jb20ubmVidWxhLmNoYXQuZXh0ZXJuYWwuUGFyYW1Jc3N1ZVIL'
    'cGFyYW1Jc3N1ZXMSGQoIaXNfZXJyb3IYAyABKAhSB2lzRXJyb3ISOwoHY29udGVudBgEIAMoCz'
    'IhLmNvbS5uZWJ1bGEuY2hhdC5leHRlcm5hbC5Db250ZW50Ugdjb250ZW50');

@$core.Deprecated('Use contentDescriptor instead')
const Content$json = {
  '1': 'Content',
  '2': [
    {'1': 'type', '3': 1, '4': 1, '5': 9, '10': 'type'},
    {'1': 'text', '3': 2, '4': 1, '5': 9, '10': 'text'},
    {'1': 'data', '3': 3, '4': 1, '5': 12, '10': 'data'},
    {'1': 'mime_type', '3': 4, '4': 1, '5': 9, '10': 'mimeType'},
  ],
};

/// Descriptor for `Content`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List contentDescriptor = $convert.base64Decode(
    'CgdDb250ZW50EhIKBHR5cGUYASABKAlSBHR5cGUSEgoEdGV4dBgCIAEoCVIEdGV4dBISCgRkYX'
    'RhGAMgASgMUgRkYXRhEhsKCW1pbWVfdHlwZRgEIAEoCVIIbWltZVR5cGU=');

@$core.Deprecated('Use paramIssueDescriptor instead')
const ParamIssue$json = {
  '1': 'ParamIssue',
  '2': [
    {'1': 'param', '3': 1, '4': 1, '5': 9, '10': 'param'},
    {'1': 'reason', '3': 2, '4': 1, '5': 9, '10': 'reason'},
    {'1': 'hint', '3': 3, '4': 1, '5': 9, '10': 'hint'},
  ],
};

/// Descriptor for `ParamIssue`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List paramIssueDescriptor = $convert.base64Decode(
    'CgpQYXJhbUlzc3VlEhQKBXBhcmFtGAEgASgJUgVwYXJhbRIWCgZyZWFzb24YAiABKAlSBnJlYX'
    'NvbhISCgRoaW50GAMgASgJUgRoaW50');
