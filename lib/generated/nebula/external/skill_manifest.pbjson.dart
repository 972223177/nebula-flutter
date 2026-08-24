// This is a generated file - do not edit.
//
// Generated from nebula/external/skill_manifest.proto.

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

@$core.Deprecated('Use listSkillManifestsRequestDescriptor instead')
const ListSkillManifestsRequest$json = {
  '1': 'ListSkillManifestsRequest',
  '2': [
    {'1': 'ids', '3': 1, '4': 3, '5': 9, '10': 'ids'},
  ],
};

/// Descriptor for `ListSkillManifestsRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List listSkillManifestsRequestDescriptor =
    $convert.base64Decode(
        'ChlMaXN0U2tpbGxNYW5pZmVzdHNSZXF1ZXN0EhAKA2lkcxgBIAMoCVIDaWRz');

@$core.Deprecated('Use listSkillManifestsResultDescriptor instead')
const ListSkillManifestsResult$json = {
  '1': 'ListSkillManifestsResult',
  '2': [
    {
      '1': 'manifests',
      '3': 1,
      '4': 3,
      '5': 11,
      '6': '.com.nebula.chat.external.SkillManifestEntry',
      '10': 'manifests'
    },
    {
      '1': 'skills_version_hash',
      '3': 2,
      '4': 1,
      '5': 9,
      '10': 'skillsVersionHash'
    },
  ],
};

/// Descriptor for `ListSkillManifestsResult`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List listSkillManifestsResultDescriptor = $convert.base64Decode(
    'ChhMaXN0U2tpbGxNYW5pZmVzdHNSZXN1bHQSSgoJbWFuaWZlc3RzGAEgAygLMiwuY29tLm5lYn'
    'VsYS5jaGF0LmV4dGVybmFsLlNraWxsTWFuaWZlc3RFbnRyeVIJbWFuaWZlc3RzEi4KE3NraWxs'
    'c192ZXJzaW9uX2hhc2gYAiABKAlSEXNraWxsc1ZlcnNpb25IYXNo');

@$core.Deprecated('Use getSkillManifestRequestDescriptor instead')
const GetSkillManifestRequest$json = {
  '1': 'GetSkillManifestRequest',
  '2': [
    {'1': 'id', '3': 1, '4': 1, '5': 9, '10': 'id'},
    {'1': 'version', '3': 2, '4': 1, '5': 9, '10': 'version'},
  ],
};

/// Descriptor for `GetSkillManifestRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getSkillManifestRequestDescriptor =
    $convert.base64Decode(
        'ChdHZXRTa2lsbE1hbmlmZXN0UmVxdWVzdBIOCgJpZBgBIAEoCVICaWQSGAoHdmVyc2lvbhgCIA'
        'EoCVIHdmVyc2lvbg==');

@$core.Deprecated('Use skillManifestEntryDescriptor instead')
const SkillManifestEntry$json = {
  '1': 'SkillManifestEntry',
  '2': [
    {'1': 'id', '3': 1, '4': 1, '5': 9, '10': 'id'},
    {'1': 'version', '3': 2, '4': 1, '5': 9, '10': 'version'},
    {'1': 'manifest_json', '3': 3, '4': 1, '5': 9, '10': 'manifestJson'},
    {'1': 'signature', '3': 4, '4': 1, '5': 9, '10': 'signature'},
    {'1': 'enabled', '3': 5, '4': 1, '5': 8, '10': 'enabled'},
    {
      '1': 'min_client_version',
      '3': 6,
      '4': 1,
      '5': 9,
      '10': 'minClientVersion'
    },
  ],
};

/// Descriptor for `SkillManifestEntry`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List skillManifestEntryDescriptor = $convert.base64Decode(
    'ChJTa2lsbE1hbmlmZXN0RW50cnkSDgoCaWQYASABKAlSAmlkEhgKB3ZlcnNpb24YAiABKAlSB3'
    'ZlcnNpb24SIwoNbWFuaWZlc3RfanNvbhgDIAEoCVIMbWFuaWZlc3RKc29uEhwKCXNpZ25hdHVy'
    'ZRgEIAEoCVIJc2lnbmF0dXJlEhgKB2VuYWJsZWQYBSABKAhSB2VuYWJsZWQSLAoSbWluX2NsaW'
    'VudF92ZXJzaW9uGAYgASgJUhBtaW5DbGllbnRWZXJzaW9u');
