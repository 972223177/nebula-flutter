// This is a generated file - do not edit.
//
// Generated from nebula/user/user.proto.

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

@$core.Deprecated('Use friendApprovalModeDescriptor instead')
const FriendApprovalMode$json = {
  '1': 'FriendApprovalMode',
  '2': [
    {'1': 'WAIT_APPROVAL', '2': 0},
    {'1': 'AUTO_ACCEPT', '2': 1},
    {'1': 'AUTO_REJECT', '2': 2},
  ],
};

/// Descriptor for `FriendApprovalMode`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List friendApprovalModeDescriptor = $convert.base64Decode(
    'ChJGcmllbmRBcHByb3ZhbE1vZGUSEQoNV0FJVF9BUFBST1ZBTBAAEg8KC0FVVE9fQUNDRVBUEA'
    'ESDwoLQVVUT19SRUpFQ1QQAg==');

@$core.Deprecated('Use loginReqDescriptor instead')
const LoginReq$json = {
  '1': 'LoginReq',
  '2': [
    {
      '1': 'username',
      '3': 1,
      '4': 1,
      '5': 9,
      '9': 0,
      '10': 'username',
      '17': true
    },
    {
      '1': 'password',
      '3': 2,
      '4': 1,
      '5': 9,
      '9': 1,
      '10': 'password',
      '17': true
    },
    {'1': 'token', '3': 3, '4': 1, '5': 9, '9': 2, '10': 'token', '17': true},
    {
      '1': 'device_type',
      '3': 4,
      '4': 1,
      '5': 14,
      '6': '.com.nebula.chat.common.DeviceType',
      '10': 'deviceType'
    },
    {
      '1': 'last_received_global_id',
      '3': 5,
      '4': 1,
      '5': 3,
      '10': 'lastReceivedGlobalId'
    },
    {'1': 'device_id', '3': 6, '4': 1, '5': 9, '10': 'deviceId'},
  ],
  '8': [
    {'1': '_username'},
    {'1': '_password'},
    {'1': '_token'},
  ],
};

/// Descriptor for `LoginReq`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List loginReqDescriptor = $convert.base64Decode(
    'CghMb2dpblJlcRIfCgh1c2VybmFtZRgBIAEoCUgAUgh1c2VybmFtZYgBARIfCghwYXNzd29yZB'
    'gCIAEoCUgBUghwYXNzd29yZIgBARIZCgV0b2tlbhgDIAEoCUgCUgV0b2tlbogBARJDCgtkZXZp'
    'Y2VfdHlwZRgEIAEoDjIiLmNvbS5uZWJ1bGEuY2hhdC5jb21tb24uRGV2aWNlVHlwZVIKZGV2aW'
    'NlVHlwZRI1ChdsYXN0X3JlY2VpdmVkX2dsb2JhbF9pZBgFIAEoA1IUbGFzdFJlY2VpdmVkR2xv'
    'YmFsSWQSGwoJZGV2aWNlX2lkGAYgASgJUghkZXZpY2VJZEILCglfdXNlcm5hbWVCCwoJX3Bhc3'
    'N3b3JkQggKBl90b2tlbg==');

@$core.Deprecated('Use loginRespDescriptor instead')
const LoginResp$json = {
  '1': 'LoginResp',
  '2': [
    {'1': 'user_id', '3': 1, '4': 1, '5': 3, '10': 'userId'},
    {'1': 'uid', '3': 2, '4': 1, '5': 3, '10': 'uid'},
    {'1': 'token', '3': 3, '4': 1, '5': 9, '10': 'token'},
    {'1': 'server_now', '3': 4, '4': 1, '5': 3, '10': 'serverNow'},
    {
      '1': 'last_read_info',
      '3': 5,
      '4': 3,
      '5': 11,
      '6': '.com.nebula.chat.user.LoginResp.LastReadInfoEntry',
      '10': 'lastReadInfo'
    },
    {
      '1': 'server_last_msg_id',
      '3': 6,
      '4': 1,
      '5': 3,
      '10': 'serverLastMsgId'
    },
    {
      '1': 'device_type',
      '3': 7,
      '4': 1,
      '5': 14,
      '6': '.com.nebula.chat.common.DeviceType',
      '10': 'deviceType'
    },
    {'1': 'device_id', '3': 8, '4': 1, '5': 9, '10': 'deviceId'},
    {
      '1': 'tools_version_hash',
      '3': 9,
      '4': 1,
      '5': 9,
      '10': 'toolsVersionHash'
    },
    {
      '1': 'skills_version_hash',
      '3': 10,
      '4': 1,
      '5': 9,
      '10': 'skillsVersionHash'
    },
  ],
  '3': [LoginResp_LastReadInfoEntry$json],
};

@$core.Deprecated('Use loginRespDescriptor instead')
const LoginResp_LastReadInfoEntry$json = {
  '1': 'LastReadInfoEntry',
  '2': [
    {'1': 'key', '3': 1, '4': 1, '5': 9, '10': 'key'},
    {'1': 'value', '3': 2, '4': 1, '5': 3, '10': 'value'},
  ],
  '7': {'7': true},
};

/// Descriptor for `LoginResp`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List loginRespDescriptor = $convert.base64Decode(
    'CglMb2dpblJlc3ASFwoHdXNlcl9pZBgBIAEoA1IGdXNlcklkEhAKA3VpZBgCIAEoA1IDdWlkEh'
    'QKBXRva2VuGAMgASgJUgV0b2tlbhIdCgpzZXJ2ZXJfbm93GAQgASgDUglzZXJ2ZXJOb3cSVwoO'
    'bGFzdF9yZWFkX2luZm8YBSADKAsyMS5jb20ubmVidWxhLmNoYXQudXNlci5Mb2dpblJlc3AuTG'
    'FzdFJlYWRJbmZvRW50cnlSDGxhc3RSZWFkSW5mbxIrChJzZXJ2ZXJfbGFzdF9tc2dfaWQYBiAB'
    'KANSD3NlcnZlckxhc3RNc2dJZBJDCgtkZXZpY2VfdHlwZRgHIAEoDjIiLmNvbS5uZWJ1bGEuY2'
    'hhdC5jb21tb24uRGV2aWNlVHlwZVIKZGV2aWNlVHlwZRIbCglkZXZpY2VfaWQYCCABKAlSCGRl'
    'dmljZUlkEiwKEnRvb2xzX3ZlcnNpb25faGFzaBgJIAEoCVIQdG9vbHNWZXJzaW9uSGFzaBIuCh'
    'Nza2lsbHNfdmVyc2lvbl9oYXNoGAogASgJUhFza2lsbHNWZXJzaW9uSGFzaBo/ChFMYXN0UmVh'
    'ZEluZm9FbnRyeRIQCgNrZXkYASABKAlSA2tleRIUCgV2YWx1ZRgCIAEoA1IFdmFsdWU6AjgB');

@$core.Deprecated('Use registerReqDescriptor instead')
const RegisterReq$json = {
  '1': 'RegisterReq',
  '2': [
    {'1': 'username', '3': 1, '4': 1, '5': 9, '10': 'username'},
    {'1': 'password', '3': 2, '4': 1, '5': 9, '10': 'password'},
    {'1': 'nickname', '3': 3, '4': 1, '5': 9, '10': 'nickname'},
    {'1': 'avatar', '3': 4, '4': 1, '5': 9, '9': 0, '10': 'avatar', '17': true},
    {
      '1': 'device_type',
      '3': 5,
      '4': 1,
      '5': 14,
      '6': '.com.nebula.chat.common.DeviceType',
      '10': 'deviceType'
    },
    {'1': 'device_id', '3': 6, '4': 1, '5': 9, '10': 'deviceId'},
  ],
  '8': [
    {'1': '_avatar'},
  ],
};

/// Descriptor for `RegisterReq`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List registerReqDescriptor = $convert.base64Decode(
    'CgtSZWdpc3RlclJlcRIaCgh1c2VybmFtZRgBIAEoCVIIdXNlcm5hbWUSGgoIcGFzc3dvcmQYAi'
    'ABKAlSCHBhc3N3b3JkEhoKCG5pY2tuYW1lGAMgASgJUghuaWNrbmFtZRIbCgZhdmF0YXIYBCAB'
    'KAlIAFIGYXZhdGFyiAEBEkMKC2RldmljZV90eXBlGAUgASgOMiIuY29tLm5lYnVsYS5jaGF0Lm'
    'NvbW1vbi5EZXZpY2VUeXBlUgpkZXZpY2VUeXBlEhsKCWRldmljZV9pZBgGIAEoCVIIZGV2aWNl'
    'SWRCCQoHX2F2YXRhcg==');

@$core.Deprecated('Use registerRespDescriptor instead')
const RegisterResp$json = {
  '1': 'RegisterResp',
  '2': [
    {'1': 'uid', '3': 1, '4': 1, '5': 3, '10': 'uid'},
    {'1': 'token', '3': 2, '4': 1, '5': 9, '10': 'token'},
    {
      '1': 'tools_version_hash',
      '3': 3,
      '4': 1,
      '5': 9,
      '10': 'toolsVersionHash'
    },
    {
      '1': 'skills_version_hash',
      '3': 4,
      '4': 1,
      '5': 9,
      '10': 'skillsVersionHash'
    },
  ],
};

/// Descriptor for `RegisterResp`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List registerRespDescriptor = $convert.base64Decode(
    'CgxSZWdpc3RlclJlc3ASEAoDdWlkGAEgASgDUgN1aWQSFAoFdG9rZW4YAiABKAlSBXRva2VuEi'
    'wKEnRvb2xzX3ZlcnNpb25faGFzaBgDIAEoCVIQdG9vbHNWZXJzaW9uSGFzaBIuChNza2lsbHNf'
    'dmVyc2lvbl9oYXNoGAQgASgJUhFza2lsbHNWZXJzaW9uSGFzaA==');

@$core.Deprecated('Use searchUserReqDescriptor instead')
const SearchUserReq$json = {
  '1': 'SearchUserReq',
  '2': [
    {'1': 'keyword', '3': 1, '4': 1, '5': 9, '10': 'keyword'},
    {'1': 'cursor', '3': 2, '4': 1, '5': 3, '10': 'cursor'},
    {'1': 'limit', '3': 3, '4': 1, '5': 5, '10': 'limit'},
  ],
};

/// Descriptor for `SearchUserReq`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List searchUserReqDescriptor = $convert.base64Decode(
    'Cg1TZWFyY2hVc2VyUmVxEhgKB2tleXdvcmQYASABKAlSB2tleXdvcmQSFgoGY3Vyc29yGAIgAS'
    'gDUgZjdXJzb3ISFAoFbGltaXQYAyABKAVSBWxpbWl0');

@$core.Deprecated('Use searchUserRespDescriptor instead')
const SearchUserResp$json = {
  '1': 'SearchUserResp',
  '2': [
    {
      '1': 'users',
      '3': 1,
      '4': 3,
      '5': 11,
      '6': '.com.nebula.chat.user.UserBrief',
      '10': 'users'
    },
    {'1': 'next_cursor', '3': 2, '4': 1, '5': 3, '10': 'nextCursor'},
    {'1': 'has_more', '3': 3, '4': 1, '5': 8, '10': 'hasMore'},
  ],
};

/// Descriptor for `SearchUserResp`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List searchUserRespDescriptor = $convert.base64Decode(
    'Cg5TZWFyY2hVc2VyUmVzcBI1CgV1c2VycxgBIAMoCzIfLmNvbS5uZWJ1bGEuY2hhdC51c2VyLl'
    'VzZXJCcmllZlIFdXNlcnMSHwoLbmV4dF9jdXJzb3IYAiABKANSCm5leHRDdXJzb3ISGQoIaGFz'
    'X21vcmUYAyABKAhSB2hhc01vcmU=');

@$core.Deprecated('Use getProfileReqDescriptor instead')
const GetProfileReq$json = {
  '1': 'GetProfileReq',
  '2': [
    {'1': 'uid', '3': 1, '4': 1, '5': 3, '10': 'uid'},
  ],
};

/// Descriptor for `GetProfileReq`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getProfileReqDescriptor =
    $convert.base64Decode('Cg1HZXRQcm9maWxlUmVxEhAKA3VpZBgBIAEoA1IDdWlk');

@$core.Deprecated('Use getProfileRespDescriptor instead')
const GetProfileResp$json = {
  '1': 'GetProfileResp',
  '2': [
    {'1': 'uid', '3': 1, '4': 1, '5': 3, '10': 'uid'},
    {'1': 'username', '3': 2, '4': 1, '5': 9, '10': 'username'},
    {'1': 'display_name', '3': 3, '4': 1, '5': 9, '10': 'displayName'},
    {'1': 'avatar_url', '3': 4, '4': 1, '5': 9, '10': 'avatarUrl'},
    {'1': 'gender', '3': 5, '4': 1, '5': 5, '10': 'gender'},
    {'1': 'bio', '3': 6, '4': 1, '5': 9, '10': 'bio'},
    {'1': 'created_at', '3': 7, '4': 1, '5': 3, '10': 'createdAt'},
  ],
};

/// Descriptor for `GetProfileResp`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getProfileRespDescriptor = $convert.base64Decode(
    'Cg5HZXRQcm9maWxlUmVzcBIQCgN1aWQYASABKANSA3VpZBIaCgh1c2VybmFtZRgCIAEoCVIIdX'
    'Nlcm5hbWUSIQoMZGlzcGxheV9uYW1lGAMgASgJUgtkaXNwbGF5TmFtZRIdCgphdmF0YXJfdXJs'
    'GAQgASgJUglhdmF0YXJVcmwSFgoGZ2VuZGVyGAUgASgFUgZnZW5kZXISEAoDYmlvGAYgASgJUg'
    'NiaW8SHQoKY3JlYXRlZF9hdBgHIAEoA1IJY3JlYXRlZEF0');

@$core.Deprecated('Use batchIdRequestDescriptor instead')
const BatchIdRequest$json = {
  '1': 'BatchIdRequest',
  '2': [
    {'1': 'uids', '3': 1, '4': 3, '5': 3, '10': 'uids'},
  ],
};

/// Descriptor for `BatchIdRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List batchIdRequestDescriptor =
    $convert.base64Decode('Cg5CYXRjaElkUmVxdWVzdBISCgR1aWRzGAEgAygDUgR1aWRz');

@$core.Deprecated('Use batchGetUserRespDescriptor instead')
const BatchGetUserResp$json = {
  '1': 'BatchGetUserResp',
  '2': [
    {
      '1': 'users',
      '3': 1,
      '4': 3,
      '5': 11,
      '6': '.com.nebula.chat.user.UserBrief',
      '10': 'users'
    },
  ],
};

/// Descriptor for `BatchGetUserResp`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List batchGetUserRespDescriptor = $convert.base64Decode(
    'ChBCYXRjaEdldFVzZXJSZXNwEjUKBXVzZXJzGAEgAygLMh8uY29tLm5lYnVsYS5jaGF0LnVzZX'
    'IuVXNlckJyaWVmUgV1c2Vycw==');

@$core.Deprecated('Use batchGetStatusRespDescriptor instead')
const BatchGetStatusResp$json = {
  '1': 'BatchGetStatusResp',
  '2': [
    {
      '1': 'statuses',
      '3': 1,
      '4': 3,
      '5': 11,
      '6': '.com.nebula.chat.user.UserOnlineStatus',
      '10': 'statuses'
    },
  ],
};

/// Descriptor for `BatchGetStatusResp`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List batchGetStatusRespDescriptor = $convert.base64Decode(
    'ChJCYXRjaEdldFN0YXR1c1Jlc3ASQgoIc3RhdHVzZXMYASADKAsyJi5jb20ubmVidWxhLmNoYX'
    'QudXNlci5Vc2VyT25saW5lU3RhdHVzUghzdGF0dXNlcw==');

@$core.Deprecated('Use setPrivacyReqDescriptor instead')
const SetPrivacyReq$json = {
  '1': 'SetPrivacyReq',
  '2': [
    {
      '1': 'hide_online_status',
      '3': 1,
      '4': 1,
      '5': 8,
      '10': 'hideOnlineStatus'
    },
    {
      '1': 'friend_approval',
      '3': 2,
      '4': 1,
      '5': 14,
      '6': '.com.nebula.chat.user.FriendApprovalMode',
      '9': 0,
      '10': 'friendApproval',
      '17': true
    },
  ],
  '8': [
    {'1': '_friend_approval'},
  ],
};

/// Descriptor for `SetPrivacyReq`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List setPrivacyReqDescriptor = $convert.base64Decode(
    'Cg1TZXRQcml2YWN5UmVxEiwKEmhpZGVfb25saW5lX3N0YXR1cxgBIAEoCFIQaGlkZU9ubGluZV'
    'N0YXR1cxJWCg9mcmllbmRfYXBwcm92YWwYAiABKA4yKC5jb20ubmVidWxhLmNoYXQudXNlci5G'
    'cmllbmRBcHByb3ZhbE1vZGVIAFIOZnJpZW5kQXBwcm92YWyIAQFCEgoQX2ZyaWVuZF9hcHByb3'
    'ZhbA==');

@$core.Deprecated('Use getPrivacyReqDescriptor instead')
const GetPrivacyReq$json = {
  '1': 'GetPrivacyReq',
};

/// Descriptor for `GetPrivacyReq`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getPrivacyReqDescriptor =
    $convert.base64Decode('Cg1HZXRQcml2YWN5UmVx');

@$core.Deprecated('Use getPrivacyRespDescriptor instead')
const GetPrivacyResp$json = {
  '1': 'GetPrivacyResp',
  '2': [
    {
      '1': 'hide_online_status',
      '3': 1,
      '4': 1,
      '5': 8,
      '10': 'hideOnlineStatus'
    },
    {
      '1': 'friend_approval',
      '3': 2,
      '4': 1,
      '5': 14,
      '6': '.com.nebula.chat.user.FriendApprovalMode',
      '10': 'friendApproval'
    },
  ],
};

/// Descriptor for `GetPrivacyResp`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getPrivacyRespDescriptor = $convert.base64Decode(
    'Cg5HZXRQcml2YWN5UmVzcBIsChJoaWRlX29ubGluZV9zdGF0dXMYASABKAhSEGhpZGVPbmxpbm'
    'VTdGF0dXMSUQoPZnJpZW5kX2FwcHJvdmFsGAIgASgOMiguY29tLm5lYnVsYS5jaGF0LnVzZXIu'
    'RnJpZW5kQXBwcm92YWxNb2RlUg5mcmllbmRBcHByb3ZhbA==');

@$core.Deprecated('Use logoutReqDescriptor instead')
const LogoutReq$json = {
  '1': 'LogoutReq',
};

/// Descriptor for `LogoutReq`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List logoutReqDescriptor =
    $convert.base64Decode('CglMb2dvdXRSZXE=');

@$core.Deprecated('Use userBriefDescriptor instead')
const UserBrief$json = {
  '1': 'UserBrief',
  '2': [
    {'1': 'uid', '3': 1, '4': 1, '5': 3, '10': 'uid'},
    {'1': 'username', '3': 2, '4': 1, '5': 9, '10': 'username'},
    {'1': 'display_name', '3': 3, '4': 1, '5': 9, '10': 'displayName'},
    {'1': 'avatar_url', '3': 4, '4': 1, '5': 9, '10': 'avatarUrl'},
    {'1': 'created_at', '3': 5, '4': 1, '5': 3, '10': 'createdAt'},
  ],
};

/// Descriptor for `UserBrief`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List userBriefDescriptor = $convert.base64Decode(
    'CglVc2VyQnJpZWYSEAoDdWlkGAEgASgDUgN1aWQSGgoIdXNlcm5hbWUYAiABKAlSCHVzZXJuYW'
    '1lEiEKDGRpc3BsYXlfbmFtZRgDIAEoCVILZGlzcGxheU5hbWUSHQoKYXZhdGFyX3VybBgEIAEo'
    'CVIJYXZhdGFyVXJsEh0KCmNyZWF0ZWRfYXQYBSABKANSCWNyZWF0ZWRBdA==');

@$core.Deprecated('Use userOnlineStatusDescriptor instead')
const UserOnlineStatus$json = {
  '1': 'UserOnlineStatus',
  '2': [
    {'1': 'uid', '3': 1, '4': 1, '5': 3, '10': 'uid'},
    {'1': 'status', '3': 2, '4': 1, '5': 5, '10': 'status'},
    {'1': 'last_active_at', '3': 3, '4': 1, '5': 3, '10': 'lastActiveAt'},
  ],
};

/// Descriptor for `UserOnlineStatus`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List userOnlineStatusDescriptor = $convert.base64Decode(
    'ChBVc2VyT25saW5lU3RhdHVzEhAKA3VpZBgBIAEoA1IDdWlkEhYKBnN0YXR1cxgCIAEoBVIGc3'
    'RhdHVzEiQKDmxhc3RfYWN0aXZlX2F0GAMgASgDUgxsYXN0QWN0aXZlQXQ=');
