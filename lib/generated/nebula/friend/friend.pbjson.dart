// This is a generated file - do not edit.
//
// Generated from nebula/friend/friend.proto.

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

@$core.Deprecated('Use friendRequestDirectionDescriptor instead')
const FriendRequestDirection$json = {
  '1': 'FriendRequestDirection',
  '2': [
    {'1': 'INCOMING', '2': 0},
    {'1': 'OUTGOING', '2': 1},
    {'1': 'BOTH', '2': 2},
  ],
};

/// Descriptor for `FriendRequestDirection`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List friendRequestDirectionDescriptor =
    $convert.base64Decode(
        'ChZGcmllbmRSZXF1ZXN0RGlyZWN0aW9uEgwKCElOQ09NSU5HEAASDAoIT1VUR09JTkcQARIICg'
        'RCT1RIEAI=');

@$core.Deprecated('Use friendRequestStatusDescriptor instead')
const FriendRequestStatus$json = {
  '1': 'FriendRequestStatus',
  '2': [
    {'1': 'PENDING', '2': 0},
    {'1': 'ACCEPTED', '2': 1},
    {'1': 'REQUEST_REJECTED', '2': 2},
  ],
};

/// Descriptor for `FriendRequestStatus`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List friendRequestStatusDescriptor = $convert.base64Decode(
    'ChNGcmllbmRSZXF1ZXN0U3RhdHVzEgsKB1BFTkRJTkcQABIMCghBQ0NFUFRFRBABEhQKEFJFUV'
    'VFU1RfUkVKRUNURUQQAg==');

@$core.Deprecated('Use friendRelationStatusDescriptor instead')
const FriendRelationStatus$json = {
  '1': 'FriendRelationStatus',
  '2': [
    {'1': 'FRIEND', '2': 0},
    {'1': 'PENDING_SENT', '2': 1},
    {'1': 'PENDING_RECEIVED', '2': 2},
    {'1': 'REJECTED', '2': 3},
    {'1': 'NONE', '2': 4},
  ],
};

/// Descriptor for `FriendRelationStatus`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List friendRelationStatusDescriptor = $convert.base64Decode(
    'ChRGcmllbmRSZWxhdGlvblN0YXR1cxIKCgZGUklFTkQQABIQCgxQRU5ESU5HX1NFTlQQARIUCh'
    'BQRU5ESU5HX1JFQ0VJVkVEEAISDAoIUkVKRUNURUQQAxIICgROT05FEAQ=');

@$core.Deprecated('Use friendAddReqDescriptor instead')
const FriendAddReq$json = {
  '1': 'FriendAddReq',
  '2': [
    {'1': 'to_uid', '3': 1, '4': 1, '5': 3, '10': 'toUid'},
    {'1': 'message', '3': 2, '4': 1, '5': 9, '10': 'message'},
  ],
};

/// Descriptor for `FriendAddReq`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List friendAddReqDescriptor = $convert.base64Decode(
    'CgxGcmllbmRBZGRSZXESFQoGdG9fdWlkGAEgASgDUgV0b1VpZBIYCgdtZXNzYWdlGAIgASgJUg'
    'dtZXNzYWdl');

@$core.Deprecated('Use friendAddRespDescriptor instead')
const FriendAddResp$json = {
  '1': 'FriendAddResp',
  '2': [
    {'1': 'request_id', '3': 1, '4': 1, '5': 3, '10': 'requestId'},
  ],
};

/// Descriptor for `FriendAddResp`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List friendAddRespDescriptor = $convert.base64Decode(
    'Cg1GcmllbmRBZGRSZXNwEh0KCnJlcXVlc3RfaWQYASABKANSCXJlcXVlc3RJZA==');

@$core.Deprecated('Use friendAcceptReqDescriptor instead')
const FriendAcceptReq$json = {
  '1': 'FriendAcceptReq',
  '2': [
    {'1': 'request_id', '3': 1, '4': 1, '5': 3, '10': 'requestId'},
  ],
};

/// Descriptor for `FriendAcceptReq`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List friendAcceptReqDescriptor = $convert.base64Decode(
    'Cg9GcmllbmRBY2NlcHRSZXESHQoKcmVxdWVzdF9pZBgBIAEoA1IJcmVxdWVzdElk');

@$core.Deprecated('Use friendRejectReqDescriptor instead')
const FriendRejectReq$json = {
  '1': 'FriendRejectReq',
  '2': [
    {'1': 'request_id', '3': 1, '4': 1, '5': 3, '10': 'requestId'},
  ],
};

/// Descriptor for `FriendRejectReq`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List friendRejectReqDescriptor = $convert.base64Decode(
    'Cg9GcmllbmRSZWplY3RSZXESHQoKcmVxdWVzdF9pZBgBIAEoA1IJcmVxdWVzdElk');

@$core.Deprecated('Use friendDeleteReqDescriptor instead')
const FriendDeleteReq$json = {
  '1': 'FriendDeleteReq',
  '2': [
    {'1': 'uid', '3': 1, '4': 1, '5': 3, '10': 'uid'},
  ],
};

/// Descriptor for `FriendDeleteReq`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List friendDeleteReqDescriptor =
    $convert.base64Decode('Cg9GcmllbmREZWxldGVSZXESEAoDdWlkGAEgASgDUgN1aWQ=');

@$core.Deprecated('Use friendListReqDescriptor instead')
const FriendListReq$json = {
  '1': 'FriendListReq',
  '2': [
    {'1': 'cursor', '3': 1, '4': 1, '5': 3, '10': 'cursor'},
    {'1': 'limit', '3': 2, '4': 1, '5': 5, '10': 'limit'},
  ],
};

/// Descriptor for `FriendListReq`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List friendListReqDescriptor = $convert.base64Decode(
    'Cg1GcmllbmRMaXN0UmVxEhYKBmN1cnNvchgBIAEoA1IGY3Vyc29yEhQKBWxpbWl0GAIgASgFUg'
    'VsaW1pdA==');

@$core.Deprecated('Use friendListRespDescriptor instead')
const FriendListResp$json = {
  '1': 'FriendListResp',
  '2': [
    {
      '1': 'friends',
      '3': 1,
      '4': 3,
      '5': 11,
      '6': '.com.nebula.chat.friend.FriendBrief',
      '10': 'friends'
    },
    {'1': 'next_cursor', '3': 2, '4': 1, '5': 3, '10': 'nextCursor'},
    {'1': 'has_more', '3': 3, '4': 1, '5': 8, '10': 'hasMore'},
  ],
};

/// Descriptor for `FriendListResp`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List friendListRespDescriptor = $convert.base64Decode(
    'Cg5GcmllbmRMaXN0UmVzcBI9CgdmcmllbmRzGAEgAygLMiMuY29tLm5lYnVsYS5jaGF0LmZyaW'
    'VuZC5GcmllbmRCcmllZlIHZnJpZW5kcxIfCgtuZXh0X2N1cnNvchgCIAEoA1IKbmV4dEN1cnNv'
    'chIZCghoYXNfbW9yZRgDIAEoCFIHaGFzTW9yZQ==');

@$core.Deprecated('Use friendBriefDescriptor instead')
const FriendBrief$json = {
  '1': 'FriendBrief',
  '2': [
    {'1': 'uid', '3': 1, '4': 1, '5': 3, '10': 'uid'},
    {'1': 'username', '3': 2, '4': 1, '5': 9, '10': 'username'},
    {'1': 'display_name', '3': 3, '4': 1, '5': 9, '10': 'displayName'},
    {'1': 'avatar_url', '3': 4, '4': 1, '5': 9, '10': 'avatarUrl'},
    {'1': 'status', '3': 5, '4': 1, '5': 5, '10': 'status'},
    {'1': 'created_at', '3': 6, '4': 1, '5': 3, '10': 'createdAt'},
  ],
};

/// Descriptor for `FriendBrief`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List friendBriefDescriptor = $convert.base64Decode(
    'CgtGcmllbmRCcmllZhIQCgN1aWQYASABKANSA3VpZBIaCgh1c2VybmFtZRgCIAEoCVIIdXNlcm'
    '5hbWUSIQoMZGlzcGxheV9uYW1lGAMgASgJUgtkaXNwbGF5TmFtZRIdCgphdmF0YXJfdXJsGAQg'
    'ASgJUglhdmF0YXJVcmwSFgoGc3RhdHVzGAUgASgFUgZzdGF0dXMSHQoKY3JlYXRlZF9hdBgGIA'
    'EoA1IJY3JlYXRlZEF0');

@$core.Deprecated('Use friendRequestsReqDescriptor instead')
const FriendRequestsReq$json = {
  '1': 'FriendRequestsReq',
  '2': [
    {
      '1': 'direction',
      '3': 1,
      '4': 1,
      '5': 14,
      '6': '.com.nebula.chat.friend.FriendRequestDirection',
      '10': 'direction'
    },
  ],
};

/// Descriptor for `FriendRequestsReq`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List friendRequestsReqDescriptor = $convert.base64Decode(
    'ChFGcmllbmRSZXF1ZXN0c1JlcRJMCglkaXJlY3Rpb24YASABKA4yLi5jb20ubmVidWxhLmNoYX'
    'QuZnJpZW5kLkZyaWVuZFJlcXVlc3REaXJlY3Rpb25SCWRpcmVjdGlvbg==');

@$core.Deprecated('Use friendRequestsRespDescriptor instead')
const FriendRequestsResp$json = {
  '1': 'FriendRequestsResp',
  '2': [
    {
      '1': 'requests',
      '3': 1,
      '4': 3,
      '5': 11,
      '6': '.com.nebula.chat.friend.FriendRequestItem',
      '10': 'requests'
    },
  ],
};

/// Descriptor for `FriendRequestsResp`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List friendRequestsRespDescriptor = $convert.base64Decode(
    'ChJGcmllbmRSZXF1ZXN0c1Jlc3ASRQoIcmVxdWVzdHMYASADKAsyKS5jb20ubmVidWxhLmNoYX'
    'QuZnJpZW5kLkZyaWVuZFJlcXVlc3RJdGVtUghyZXF1ZXN0cw==');

@$core.Deprecated('Use friendRequestItemDescriptor instead')
const FriendRequestItem$json = {
  '1': 'FriendRequestItem',
  '2': [
    {'1': 'request_id', '3': 1, '4': 1, '5': 3, '10': 'requestId'},
    {'1': 'from_uid', '3': 2, '4': 1, '5': 3, '10': 'fromUid'},
    {'1': 'from_username', '3': 3, '4': 1, '5': 9, '10': 'fromUsername'},
    {'1': 'from_avatar', '3': 4, '4': 1, '5': 9, '10': 'fromAvatar'},
    {'1': 'message', '3': 5, '4': 1, '5': 9, '10': 'message'},
    {
      '1': 'status',
      '3': 6,
      '4': 1,
      '5': 14,
      '6': '.com.nebula.chat.friend.FriendRequestStatus',
      '10': 'status'
    },
    {'1': 'created_at', '3': 7, '4': 1, '5': 3, '10': 'createdAt'},
    {
      '1': 'direction',
      '3': 8,
      '4': 1,
      '5': 14,
      '6': '.com.nebula.chat.friend.FriendRequestDirection',
      '10': 'direction'
    },
  ],
};

/// Descriptor for `FriendRequestItem`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List friendRequestItemDescriptor = $convert.base64Decode(
    'ChFGcmllbmRSZXF1ZXN0SXRlbRIdCgpyZXF1ZXN0X2lkGAEgASgDUglyZXF1ZXN0SWQSGQoIZn'
    'JvbV91aWQYAiABKANSB2Zyb21VaWQSIwoNZnJvbV91c2VybmFtZRgDIAEoCVIMZnJvbVVzZXJu'
    'YW1lEh8KC2Zyb21fYXZhdGFyGAQgASgJUgpmcm9tQXZhdGFyEhgKB21lc3NhZ2UYBSABKAlSB2'
    '1lc3NhZ2USQwoGc3RhdHVzGAYgASgOMisuY29tLm5lYnVsYS5jaGF0LmZyaWVuZC5GcmllbmRS'
    'ZXF1ZXN0U3RhdHVzUgZzdGF0dXMSHQoKY3JlYXRlZF9hdBgHIAEoA1IJY3JlYXRlZEF0EkwKCW'
    'RpcmVjdGlvbhgIIAEoDjIuLmNvbS5uZWJ1bGEuY2hhdC5mcmllbmQuRnJpZW5kUmVxdWVzdERp'
    'cmVjdGlvblIJZGlyZWN0aW9u');

@$core.Deprecated('Use friendRequestPayloadDescriptor instead')
const FriendRequestPayload$json = {
  '1': 'FriendRequestPayload',
  '2': [
    {'1': 'request_id', '3': 1, '4': 1, '5': 3, '10': 'requestId'},
    {'1': 'from_uid', '3': 2, '4': 1, '5': 3, '10': 'fromUid'},
    {'1': 'from_username', '3': 3, '4': 1, '5': 9, '10': 'fromUsername'},
    {'1': 'from_avatar', '3': 4, '4': 1, '5': 9, '10': 'fromAvatar'},
    {'1': 'message', '3': 5, '4': 1, '5': 9, '10': 'message'},
  ],
};

/// Descriptor for `FriendRequestPayload`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List friendRequestPayloadDescriptor = $convert.base64Decode(
    'ChRGcmllbmRSZXF1ZXN0UGF5bG9hZBIdCgpyZXF1ZXN0X2lkGAEgASgDUglyZXF1ZXN0SWQSGQ'
    'oIZnJvbV91aWQYAiABKANSB2Zyb21VaWQSIwoNZnJvbV91c2VybmFtZRgDIAEoCVIMZnJvbVVz'
    'ZXJuYW1lEh8KC2Zyb21fYXZhdGFyGAQgASgJUgpmcm9tQXZhdGFyEhgKB21lc3NhZ2UYBSABKA'
    'lSB21lc3NhZ2U=');

@$core.Deprecated('Use friendAcceptedPayloadDescriptor instead')
const FriendAcceptedPayload$json = {
  '1': 'FriendAcceptedPayload',
  '2': [
    {'1': 'uid', '3': 1, '4': 1, '5': 3, '10': 'uid'},
    {'1': 'conversation_id', '3': 2, '4': 1, '5': 9, '10': 'conversationId'},
  ],
};

/// Descriptor for `FriendAcceptedPayload`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List friendAcceptedPayloadDescriptor = $convert.base64Decode(
    'ChVGcmllbmRBY2NlcHRlZFBheWxvYWQSEAoDdWlkGAEgASgDUgN1aWQSJwoPY29udmVyc2F0aW'
    '9uX2lkGAIgASgJUg5jb252ZXJzYXRpb25JZA==');

@$core.Deprecated('Use statusChangedPayloadDescriptor instead')
const StatusChangedPayload$json = {
  '1': 'StatusChangedPayload',
  '2': [
    {'1': 'uid', '3': 1, '4': 1, '5': 3, '10': 'uid'},
    {'1': 'status', '3': 2, '4': 1, '5': 5, '10': 'status'},
  ],
};

/// Descriptor for `StatusChangedPayload`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List statusChangedPayloadDescriptor = $convert.base64Decode(
    'ChRTdGF0dXNDaGFuZ2VkUGF5bG9hZBIQCgN1aWQYASABKANSA3VpZBIWCgZzdGF0dXMYAiABKA'
    'VSBnN0YXR1cw==');

@$core.Deprecated('Use friendCheckRelationReqDescriptor instead')
const FriendCheckRelationReq$json = {
  '1': 'FriendCheckRelationReq',
  '2': [
    {'1': 'uid', '3': 1, '4': 1, '5': 3, '10': 'uid'},
  ],
};

/// Descriptor for `FriendCheckRelationReq`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List friendCheckRelationReqDescriptor = $convert
    .base64Decode('ChZGcmllbmRDaGVja1JlbGF0aW9uUmVxEhAKA3VpZBgBIAEoA1IDdWlk');

@$core.Deprecated('Use friendCheckRelationRespDescriptor instead')
const FriendCheckRelationResp$json = {
  '1': 'FriendCheckRelationResp',
  '2': [
    {
      '1': 'status',
      '3': 1,
      '4': 1,
      '5': 14,
      '6': '.com.nebula.chat.friend.FriendRelationStatus',
      '10': 'status'
    },
    {'1': 'request_id', '3': 2, '4': 1, '5': 3, '10': 'requestId'},
  ],
};

/// Descriptor for `FriendCheckRelationResp`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List friendCheckRelationRespDescriptor = $convert.base64Decode(
    'ChdGcmllbmRDaGVja1JlbGF0aW9uUmVzcBJECgZzdGF0dXMYASABKA4yLC5jb20ubmVidWxhLm'
    'NoYXQuZnJpZW5kLkZyaWVuZFJlbGF0aW9uU3RhdHVzUgZzdGF0dXMSHQoKcmVxdWVzdF9pZBgC'
    'IAEoA1IJcmVxdWVzdElk');

@$core.Deprecated('Use friendBatchCheckRelationReqDescriptor instead')
const FriendBatchCheckRelationReq$json = {
  '1': 'FriendBatchCheckRelationReq',
  '2': [
    {'1': 'uids', '3': 1, '4': 3, '5': 3, '10': 'uids'},
  ],
};

/// Descriptor for `FriendBatchCheckRelationReq`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List friendBatchCheckRelationReqDescriptor =
    $convert.base64Decode(
        'ChtGcmllbmRCYXRjaENoZWNrUmVsYXRpb25SZXESEgoEdWlkcxgBIAMoA1IEdWlkcw==');

@$core.Deprecated('Use friendBatchCheckRelationRespDescriptor instead')
const FriendBatchCheckRelationResp$json = {
  '1': 'FriendBatchCheckRelationResp',
  '2': [
    {
      '1': 'items',
      '3': 1,
      '4': 3,
      '5': 11,
      '6': '.com.nebula.chat.friend.FriendRelationItem',
      '10': 'items'
    },
  ],
};

/// Descriptor for `FriendBatchCheckRelationResp`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List friendBatchCheckRelationRespDescriptor =
    $convert.base64Decode(
        'ChxGcmllbmRCYXRjaENoZWNrUmVsYXRpb25SZXNwEkAKBWl0ZW1zGAEgAygLMiouY29tLm5lYn'
        'VsYS5jaGF0LmZyaWVuZC5GcmllbmRSZWxhdGlvbkl0ZW1SBWl0ZW1z');

@$core.Deprecated('Use friendRelationItemDescriptor instead')
const FriendRelationItem$json = {
  '1': 'FriendRelationItem',
  '2': [
    {'1': 'uid', '3': 1, '4': 1, '5': 3, '10': 'uid'},
    {
      '1': 'status',
      '3': 2,
      '4': 1,
      '5': 14,
      '6': '.com.nebula.chat.friend.FriendRelationStatus',
      '10': 'status'
    },
    {'1': 'request_id', '3': 3, '4': 1, '5': 3, '10': 'requestId'},
  ],
};

/// Descriptor for `FriendRelationItem`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List friendRelationItemDescriptor = $convert.base64Decode(
    'ChJGcmllbmRSZWxhdGlvbkl0ZW0SEAoDdWlkGAEgASgDUgN1aWQSRAoGc3RhdHVzGAIgASgOMi'
    'wuY29tLm5lYnVsYS5jaGF0LmZyaWVuZC5GcmllbmRSZWxhdGlvblN0YXR1c1IGc3RhdHVzEh0K'
    'CnJlcXVlc3RfaWQYAyABKANSCXJlcXVlc3RJZA==');
