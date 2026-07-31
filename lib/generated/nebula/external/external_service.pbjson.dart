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

@$core.Deprecated('Use ipLocationRequestDescriptor instead')
const IpLocationRequest$json = {
  '1': 'IpLocationRequest',
};

/// Descriptor for `IpLocationRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List ipLocationRequestDescriptor =
    $convert.base64Decode('ChFJcExvY2F0aW9uUmVxdWVzdA==');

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

@$core.Deprecated('Use serviceDescriptorDescriptor instead')
const ServiceDescriptor$json = {
  '1': 'ServiceDescriptor',
  '2': [
    {'1': 'id', '3': 1, '4': 1, '5': 9, '10': 'id'},
    {'1': 'name', '3': 2, '4': 1, '5': 9, '10': 'name'},
    {'1': 'description', '3': 3, '4': 1, '5': 9, '10': 'description'},
    {'1': 'category', '3': 4, '4': 1, '5': 9, '10': 'category'},
    {'1': 'input_schema_json', '3': 5, '4': 1, '5': 9, '10': 'inputSchemaJson'},
    {
      '1': 'output_schema_json',
      '3': 6,
      '4': 1,
      '5': 9,
      '10': 'outputSchemaJson'
    },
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
  ],
};

/// Descriptor for `ServiceDescriptor`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List serviceDescriptorDescriptor = $convert.base64Decode(
    'ChFTZXJ2aWNlRGVzY3JpcHRvchIOCgJpZBgBIAEoCVICaWQSEgoEbmFtZRgCIAEoCVIEbmFtZR'
    'IgCgtkZXNjcmlwdGlvbhgDIAEoCVILZGVzY3JpcHRpb24SGgoIY2F0ZWdvcnkYBCABKAlSCGNh'
    'dGVnb3J5EioKEWlucHV0X3NjaGVtYV9qc29uGAUgASgJUg9pbnB1dFNjaGVtYUpzb24SLAoSb3'
    'V0cHV0X3NjaGVtYV9qc29uGAYgASgJUhBvdXRwdXRTY2hlbWFKc29uEkIKCnJpc2tfbGV2ZWwY'
    'ByABKA4yIy5jb20ubmVidWxhLmNoYXQuZXh0ZXJuYWwuUmlza0xldmVsUglyaXNrTGV2ZWwSGA'
    'oHdmVyc2lvbhgIIAEoCVIHdmVyc2lvbhIyChVyZXF1aXJlc191c2VyX2NvbnNlbnQYCSABKAhS'
    'E3JlcXVpcmVzVXNlckNvbnNlbnQ=');

@$core.Deprecated('Use listServicesRequestDescriptor instead')
const ListServicesRequest$json = {
  '1': 'ListServicesRequest',
  '2': [
    {'1': 'category', '3': 1, '4': 1, '5': 9, '10': 'category'},
    {'1': 'only_available', '3': 2, '4': 1, '5': 8, '10': 'onlyAvailable'},
    {'1': 'ids', '3': 3, '4': 3, '5': 9, '10': 'ids'},
    {'1': 'search_keyword', '3': 4, '4': 1, '5': 9, '10': 'searchKeyword'},
  ],
};

/// Descriptor for `ListServicesRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List listServicesRequestDescriptor = $convert.base64Decode(
    'ChNMaXN0U2VydmljZXNSZXF1ZXN0EhoKCGNhdGVnb3J5GAEgASgJUghjYXRlZ29yeRIlCg5vbm'
    'x5X2F2YWlsYWJsZRgCIAEoCFINb25seUF2YWlsYWJsZRIQCgNpZHMYAyADKAlSA2lkcxIlCg5z'
    'ZWFyY2hfa2V5d29yZBgEIAEoCVINc2VhcmNoS2V5d29yZA==');

@$core.Deprecated('Use listServicesResponseDescriptor instead')
const ListServicesResponse$json = {
  '1': 'ListServicesResponse',
  '2': [
    {
      '1': 'services',
      '3': 1,
      '4': 3,
      '5': 11,
      '6': '.com.nebula.chat.external.ServiceDescriptor',
      '10': 'services'
    },
    {'1': 'cache_ttl_seconds', '3': 2, '4': 1, '5': 3, '10': 'cacheTtlSeconds'},
    {'1': 'version_hash', '3': 3, '4': 1, '5': 9, '10': 'versionHash'},
  ],
};

/// Descriptor for `ListServicesResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List listServicesResponseDescriptor = $convert.base64Decode(
    'ChRMaXN0U2VydmljZXNSZXNwb25zZRJHCghzZXJ2aWNlcxgBIAMoCzIrLmNvbS5uZWJ1bGEuY2'
    'hhdC5leHRlcm5hbC5TZXJ2aWNlRGVzY3JpcHRvclIIc2VydmljZXMSKgoRY2FjaGVfdHRsX3Nl'
    'Y29uZHMYAiABKANSD2NhY2hlVHRsU2Vjb25kcxIhCgx2ZXJzaW9uX2hhc2gYAyABKAlSC3Zlcn'
    'Npb25IYXNo');

@$core.Deprecated('Use callServiceRequestDescriptor instead')
const CallServiceRequest$json = {
  '1': 'CallServiceRequest',
  '2': [
    {'1': 'service_id', '3': 1, '4': 1, '5': 9, '10': 'serviceId'},
    {'1': 'params_json', '3': 2, '4': 1, '5': 9, '10': 'paramsJson'},
  ],
};

/// Descriptor for `CallServiceRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List callServiceRequestDescriptor = $convert.base64Decode(
    'ChJDYWxsU2VydmljZVJlcXVlc3QSHQoKc2VydmljZV9pZBgBIAEoCVIJc2VydmljZUlkEh8KC3'
    'BhcmFtc19qc29uGAIgASgJUgpwYXJhbXNKc29u');

@$core.Deprecated('Use callServiceResponseDescriptor instead')
const CallServiceResponse$json = {
  '1': 'CallServiceResponse',
  '2': [
    {'1': 'result_json', '3': 1, '4': 1, '5': 9, '10': 'resultJson'},
  ],
};

/// Descriptor for `CallServiceResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List callServiceResponseDescriptor = $convert.base64Decode(
    'ChNDYWxsU2VydmljZVJlc3BvbnNlEh8KC3Jlc3VsdF9qc29uGAEgASgJUgpyZXN1bHRKc29u');
