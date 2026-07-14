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

@$core.Deprecated('Use weatherRequestDescriptor instead')
const WeatherRequest$json = {
  '1': 'WeatherRequest',
  '2': [
    {'1': 'city', '3': 1, '4': 1, '5': 9, '10': 'city'},
  ],
};

/// Descriptor for `WeatherRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List weatherRequestDescriptor =
    $convert.base64Decode('Cg5XZWF0aGVyUmVxdWVzdBISCgRjaXR5GAEgASgJUgRjaXR5');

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
