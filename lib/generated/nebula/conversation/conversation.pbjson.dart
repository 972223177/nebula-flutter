// This is a generated file - do not edit.
//
// Generated from nebula/conversation/conversation.proto.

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

@$core.Deprecated('Use conversationTypeDescriptor instead')
const ConversationType$json = {
  '1': 'ConversationType',
  '2': [
    {'1': 'CONVERSATION_TYPE_UNKNOWN', '2': 0},
    {'1': 'PRIVATE', '2': 1},
    {'1': 'GROUP', '2': 2},
  ],
};

/// Descriptor for `ConversationType`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List conversationTypeDescriptor = $convert.base64Decode(
    'ChBDb252ZXJzYXRpb25UeXBlEh0KGUNPTlZFUlNBVElPTl9UWVBFX1VOS05PV04QABILCgdQUk'
    'lWQVRFEAESCQoFR1JPVVAQAg==');

@$core.Deprecated('Use convListReqDescriptor instead')
const ConvListReq$json = {
  '1': 'ConvListReq',
  '2': [
    {'1': 'limit', '3': 1, '4': 1, '5': 5, '10': 'limit'},
    {'1': 'cursor', '3': 2, '4': 1, '5': 3, '10': 'cursor'},
  ],
};

/// Descriptor for `ConvListReq`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List convListReqDescriptor = $convert.base64Decode(
    'CgtDb252TGlzdFJlcRIUCgVsaW1pdBgBIAEoBVIFbGltaXQSFgoGY3Vyc29yGAIgASgDUgZjdX'
    'Jzb3I=');

@$core.Deprecated('Use convListRespDescriptor instead')
const ConvListResp$json = {
  '1': 'ConvListResp',
  '2': [
    {
      '1': 'conversations',
      '3': 1,
      '4': 3,
      '5': 11,
      '6': '.com.nebula.chat.conversation.ConversationBrief',
      '10': 'conversations'
    },
    {'1': 'has_more', '3': 2, '4': 1, '5': 8, '10': 'hasMore'},
  ],
};

/// Descriptor for `ConvListResp`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List convListRespDescriptor = $convert.base64Decode(
    'CgxDb252TGlzdFJlc3ASVQoNY29udmVyc2F0aW9ucxgBIAMoCzIvLmNvbS5uZWJ1bGEuY2hhdC'
    '5jb252ZXJzYXRpb24uQ29udmVyc2F0aW9uQnJpZWZSDWNvbnZlcnNhdGlvbnMSGQoIaGFzX21v'
    'cmUYAiABKAhSB2hhc01vcmU=');

@$core.Deprecated('Use createGroupReqDescriptor instead')
const CreateGroupReq$json = {
  '1': 'CreateGroupReq',
  '2': [
    {'1': 'name', '3': 1, '4': 1, '5': 9, '10': 'name'},
    {'1': 'member_uids', '3': 2, '4': 3, '5': 3, '10': 'memberUids'},
  ],
};

/// Descriptor for `CreateGroupReq`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List createGroupReqDescriptor = $convert.base64Decode(
    'Cg5DcmVhdGVHcm91cFJlcRISCgRuYW1lGAEgASgJUgRuYW1lEh8KC21lbWJlcl91aWRzGAIgAy'
    'gDUgptZW1iZXJVaWRz');

@$core.Deprecated('Use createGroupRespDescriptor instead')
const CreateGroupResp$json = {
  '1': 'CreateGroupResp',
  '2': [
    {'1': 'conversation_id', '3': 1, '4': 1, '5': 9, '10': 'conversationId'},
    {'1': 'name', '3': 2, '4': 1, '5': 9, '10': 'name'},
  ],
};

/// Descriptor for `CreateGroupResp`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List createGroupRespDescriptor = $convert.base64Decode(
    'Cg9DcmVhdGVHcm91cFJlc3ASJwoPY29udmVyc2F0aW9uX2lkGAEgASgJUg5jb252ZXJzYXRpb2'
    '5JZBISCgRuYW1lGAIgASgJUgRuYW1l');

@$core.Deprecated('Use inviteMemberReqDescriptor instead')
const InviteMemberReq$json = {
  '1': 'InviteMemberReq',
  '2': [
    {'1': 'conversation_id', '3': 1, '4': 1, '5': 9, '10': 'conversationId'},
    {'1': 'uids', '3': 2, '4': 3, '5': 3, '10': 'uids'},
  ],
};

/// Descriptor for `InviteMemberReq`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List inviteMemberReqDescriptor = $convert.base64Decode(
    'Cg9JbnZpdGVNZW1iZXJSZXESJwoPY29udmVyc2F0aW9uX2lkGAEgASgJUg5jb252ZXJzYXRpb2'
    '5JZBISCgR1aWRzGAIgAygDUgR1aWRz');

@$core.Deprecated('Use leaveGroupReqDescriptor instead')
const LeaveGroupReq$json = {
  '1': 'LeaveGroupReq',
  '2': [
    {'1': 'conversation_id', '3': 1, '4': 1, '5': 9, '10': 'conversationId'},
  ],
};

/// Descriptor for `LeaveGroupReq`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List leaveGroupReqDescriptor = $convert.base64Decode(
    'Cg1MZWF2ZUdyb3VwUmVxEicKD2NvbnZlcnNhdGlvbl9pZBgBIAEoCVIOY29udmVyc2F0aW9uSW'
    'Q=');

@$core.Deprecated('Use kickMemberReqDescriptor instead')
const KickMemberReq$json = {
  '1': 'KickMemberReq',
  '2': [
    {'1': 'conversation_id', '3': 1, '4': 1, '5': 9, '10': 'conversationId'},
    {'1': 'uid', '3': 2, '4': 1, '5': 3, '10': 'uid'},
  ],
};

/// Descriptor for `KickMemberReq`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List kickMemberReqDescriptor = $convert.base64Decode(
    'Cg1LaWNrTWVtYmVyUmVxEicKD2NvbnZlcnNhdGlvbl9pZBgBIAEoCVIOY29udmVyc2F0aW9uSW'
    'QSEAoDdWlkGAIgASgDUgN1aWQ=');

@$core.Deprecated('Use editGroupReqDescriptor instead')
const EditGroupReq$json = {
  '1': 'EditGroupReq',
  '2': [
    {'1': 'conversation_id', '3': 1, '4': 1, '5': 9, '10': 'conversationId'},
    {'1': 'name', '3': 2, '4': 1, '5': 9, '9': 0, '10': 'name', '17': true},
    {
      '1': 'avatar_url',
      '3': 3,
      '4': 1,
      '5': 9,
      '9': 1,
      '10': 'avatarUrl',
      '17': true
    },
  ],
  '8': [
    {'1': '_name'},
    {'1': '_avatar_url'},
  ],
};

/// Descriptor for `EditGroupReq`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List editGroupReqDescriptor = $convert.base64Decode(
    'CgxFZGl0R3JvdXBSZXESJwoPY29udmVyc2F0aW9uX2lkGAEgASgJUg5jb252ZXJzYXRpb25JZB'
    'IXCgRuYW1lGAIgASgJSABSBG5hbWWIAQESIgoKYXZhdGFyX3VybBgDIAEoCUgBUglhdmF0YXJV'
    'cmyIAQFCBwoFX25hbWVCDQoLX2F2YXRhcl91cmw=');

@$core.Deprecated('Use groupMembersReqDescriptor instead')
const GroupMembersReq$json = {
  '1': 'GroupMembersReq',
  '2': [
    {'1': 'conversation_id', '3': 1, '4': 1, '5': 9, '10': 'conversationId'},
  ],
};

/// Descriptor for `GroupMembersReq`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List groupMembersReqDescriptor = $convert.base64Decode(
    'Cg9Hcm91cE1lbWJlcnNSZXESJwoPY29udmVyc2F0aW9uX2lkGAEgASgJUg5jb252ZXJzYXRpb2'
    '5JZA==');

@$core.Deprecated('Use groupMembersRespDescriptor instead')
const GroupMembersResp$json = {
  '1': 'GroupMembersResp',
  '2': [
    {
      '1': 'members',
      '3': 1,
      '4': 3,
      '5': 11,
      '6': '.com.nebula.chat.group.GroupMember',
      '10': 'members'
    },
  ],
};

/// Descriptor for `GroupMembersResp`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List groupMembersRespDescriptor = $convert.base64Decode(
    'ChBHcm91cE1lbWJlcnNSZXNwEjwKB21lbWJlcnMYASADKAsyIi5jb20ubmVidWxhLmNoYXQuZ3'
    'JvdXAuR3JvdXBNZW1iZXJSB21lbWJlcnM=');

@$core.Deprecated('Use conversationBriefDescriptor instead')
const ConversationBrief$json = {
  '1': 'ConversationBrief',
  '2': [
    {'1': 'conversation_id', '3': 1, '4': 1, '5': 9, '10': 'conversationId'},
    {
      '1': 'type',
      '3': 2,
      '4': 1,
      '5': 14,
      '6': '.com.nebula.chat.conversation.ConversationType',
      '10': 'type'
    },
    {'1': 'name', '3': 3, '4': 1, '5': 9, '10': 'name'},
    {'1': 'avatar_url', '3': 4, '4': 1, '5': 9, '10': 'avatarUrl'},
    {'1': 'last_message_id', '3': 5, '4': 1, '5': 3, '10': 'lastMessageId'},
    {
      '1': 'last_message_preview',
      '3': 6,
      '4': 1,
      '5': 9,
      '10': 'lastMessagePreview'
    },
    {'1': 'last_message_ts', '3': 7, '4': 1, '5': 3, '10': 'lastMessageTs'},
    {'1': 'last_updated_at', '3': 8, '4': 1, '5': 3, '10': 'lastUpdatedAt'},
    {'1': 'last_read_msg_id', '3': 9, '4': 1, '5': 3, '10': 'lastReadMsgId'},
  ],
};

/// Descriptor for `ConversationBrief`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List conversationBriefDescriptor = $convert.base64Decode(
    'ChFDb252ZXJzYXRpb25CcmllZhInCg9jb252ZXJzYXRpb25faWQYASABKAlSDmNvbnZlcnNhdG'
    'lvbklkEkIKBHR5cGUYAiABKA4yLi5jb20ubmVidWxhLmNoYXQuY29udmVyc2F0aW9uLkNvbnZl'
    'cnNhdGlvblR5cGVSBHR5cGUSEgoEbmFtZRgDIAEoCVIEbmFtZRIdCgphdmF0YXJfdXJsGAQgAS'
    'gJUglhdmF0YXJVcmwSJgoPbGFzdF9tZXNzYWdlX2lkGAUgASgDUg1sYXN0TWVzc2FnZUlkEjAK'
    'FGxhc3RfbWVzc2FnZV9wcmV2aWV3GAYgASgJUhJsYXN0TWVzc2FnZVByZXZpZXcSJgoPbGFzdF'
    '9tZXNzYWdlX3RzGAcgASgDUg1sYXN0TWVzc2FnZVRzEiYKD2xhc3RfdXBkYXRlZF9hdBgIIAEo'
    'A1INbGFzdFVwZGF0ZWRBdBInChBsYXN0X3JlYWRfbXNnX2lkGAkgASgDUg1sYXN0UmVhZE1zZ0'
    'lk');

@$core.Deprecated('Use groupCreatedPayloadDescriptor instead')
const GroupCreatedPayload$json = {
  '1': 'GroupCreatedPayload',
  '2': [
    {'1': 'conversation_id', '3': 1, '4': 1, '5': 9, '10': 'conversationId'},
    {'1': 'name', '3': 2, '4': 1, '5': 9, '10': 'name'},
    {'1': 'creator_uid', '3': 3, '4': 1, '5': 3, '10': 'creatorUid'},
  ],
};

/// Descriptor for `GroupCreatedPayload`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List groupCreatedPayloadDescriptor = $convert.base64Decode(
    'ChNHcm91cENyZWF0ZWRQYXlsb2FkEicKD2NvbnZlcnNhdGlvbl9pZBgBIAEoCVIOY29udmVyc2'
    'F0aW9uSWQSEgoEbmFtZRgCIAEoCVIEbmFtZRIfCgtjcmVhdG9yX3VpZBgDIAEoA1IKY3JlYXRv'
    'clVpZA==');

@$core.Deprecated('Use memberJoinedPayloadDescriptor instead')
const MemberJoinedPayload$json = {
  '1': 'MemberJoinedPayload',
  '2': [
    {'1': 'conversation_id', '3': 1, '4': 1, '5': 9, '10': 'conversationId'},
    {'1': 'uids', '3': 2, '4': 3, '5': 3, '10': 'uids'},
    {'1': 'inviter_uid', '3': 3, '4': 1, '5': 3, '10': 'inviterUid'},
  ],
};

/// Descriptor for `MemberJoinedPayload`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List memberJoinedPayloadDescriptor = $convert.base64Decode(
    'ChNNZW1iZXJKb2luZWRQYXlsb2FkEicKD2NvbnZlcnNhdGlvbl9pZBgBIAEoCVIOY29udmVyc2'
    'F0aW9uSWQSEgoEdWlkcxgCIAMoA1IEdWlkcxIfCgtpbnZpdGVyX3VpZBgDIAEoA1IKaW52aXRl'
    'clVpZA==');

@$core.Deprecated('Use memberLeftPayloadDescriptor instead')
const MemberLeftPayload$json = {
  '1': 'MemberLeftPayload',
  '2': [
    {'1': 'conversation_id', '3': 1, '4': 1, '5': 9, '10': 'conversationId'},
    {'1': 'uid', '3': 2, '4': 1, '5': 3, '10': 'uid'},
  ],
};

/// Descriptor for `MemberLeftPayload`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List memberLeftPayloadDescriptor = $convert.base64Decode(
    'ChFNZW1iZXJMZWZ0UGF5bG9hZBInCg9jb252ZXJzYXRpb25faWQYASABKAlSDmNvbnZlcnNhdG'
    'lvbklkEhAKA3VpZBgCIAEoA1IDdWlk');

@$core.Deprecated('Use memberKickedPayloadDescriptor instead')
const MemberKickedPayload$json = {
  '1': 'MemberKickedPayload',
  '2': [
    {'1': 'conversation_id', '3': 1, '4': 1, '5': 9, '10': 'conversationId'},
    {'1': 'uid', '3': 2, '4': 1, '5': 3, '10': 'uid'},
  ],
};

/// Descriptor for `MemberKickedPayload`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List memberKickedPayloadDescriptor = $convert.base64Decode(
    'ChNNZW1iZXJLaWNrZWRQYXlsb2FkEicKD2NvbnZlcnNhdGlvbl9pZBgBIAEoCVIOY29udmVyc2'
    'F0aW9uSWQSEAoDdWlkGAIgASgDUgN1aWQ=');

@$core.Deprecated('Use groupUpdatedPayloadDescriptor instead')
const GroupUpdatedPayload$json = {
  '1': 'GroupUpdatedPayload',
  '2': [
    {'1': 'conversation_id', '3': 1, '4': 1, '5': 9, '10': 'conversationId'},
    {'1': 'name', '3': 2, '4': 1, '5': 9, '9': 0, '10': 'name', '17': true},
    {
      '1': 'avatar_url',
      '3': 3,
      '4': 1,
      '5': 9,
      '9': 1,
      '10': 'avatarUrl',
      '17': true
    },
  ],
  '8': [
    {'1': '_name'},
    {'1': '_avatar_url'},
  ],
};

/// Descriptor for `GroupUpdatedPayload`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List groupUpdatedPayloadDescriptor = $convert.base64Decode(
    'ChNHcm91cFVwZGF0ZWRQYXlsb2FkEicKD2NvbnZlcnNhdGlvbl9pZBgBIAEoCVIOY29udmVyc2'
    'F0aW9uSWQSFwoEbmFtZRgCIAEoCUgAUgRuYW1liAEBEiIKCmF2YXRhcl91cmwYAyABKAlIAVIJ'
    'YXZhdGFyVXJsiAEBQgcKBV9uYW1lQg0KC19hdmF0YXJfdXJs');

@$core.Deprecated('Use groupInvitedPayloadDescriptor instead')
const GroupInvitedPayload$json = {
  '1': 'GroupInvitedPayload',
  '2': [
    {'1': 'conversation_id', '3': 1, '4': 1, '5': 9, '10': 'conversationId'},
    {'1': 'name', '3': 2, '4': 1, '5': 9, '10': 'name'},
    {'1': 'inviter_uid', '3': 3, '4': 1, '5': 3, '10': 'inviterUid'},
  ],
};

/// Descriptor for `GroupInvitedPayload`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List groupInvitedPayloadDescriptor = $convert.base64Decode(
    'ChNHcm91cEludml0ZWRQYXlsb2FkEicKD2NvbnZlcnNhdGlvbl9pZBgBIAEoCVIOY29udmVyc2'
    'F0aW9uSWQSEgoEbmFtZRgCIAEoCVIEbmFtZRIfCgtpbnZpdGVyX3VpZBgDIAEoA1IKaW52aXRl'
    'clVpZA==');

@$core.Deprecated('Use groupDissolvedPayloadDescriptor instead')
const GroupDissolvedPayload$json = {
  '1': 'GroupDissolvedPayload',
  '2': [
    {'1': 'conversation_id', '3': 1, '4': 1, '5': 9, '10': 'conversationId'},
  ],
};

/// Descriptor for `GroupDissolvedPayload`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List groupDissolvedPayloadDescriptor = $convert.base64Decode(
    'ChVHcm91cERpc3NvbHZlZFBheWxvYWQSJwoPY29udmVyc2F0aW9uX2lkGAEgASgJUg5jb252ZX'
    'JzYXRpb25JZA==');

@$core.Deprecated('Use groupListReqDescriptor instead')
const GroupListReq$json = {
  '1': 'GroupListReq',
  '2': [
    {'1': 'limit', '3': 1, '4': 1, '5': 5, '10': 'limit'},
    {'1': 'cursor', '3': 2, '4': 1, '5': 3, '10': 'cursor'},
  ],
};

/// Descriptor for `GroupListReq`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List groupListReqDescriptor = $convert.base64Decode(
    'CgxHcm91cExpc3RSZXESFAoFbGltaXQYASABKAVSBWxpbWl0EhYKBmN1cnNvchgCIAEoA1IGY3'
    'Vyc29y');

@$core.Deprecated('Use groupListRespDescriptor instead')
const GroupListResp$json = {
  '1': 'GroupListResp',
  '2': [
    {
      '1': 'groups',
      '3': 1,
      '4': 3,
      '5': 11,
      '6': '.com.nebula.chat.conversation.ConversationBrief',
      '10': 'groups'
    },
    {'1': 'has_more', '3': 2, '4': 1, '5': 8, '10': 'hasMore'},
  ],
};

/// Descriptor for `GroupListResp`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List groupListRespDescriptor = $convert.base64Decode(
    'Cg1Hcm91cExpc3RSZXNwEkcKBmdyb3VwcxgBIAMoCzIvLmNvbS5uZWJ1bGEuY2hhdC5jb252ZX'
    'JzYXRpb24uQ29udmVyc2F0aW9uQnJpZWZSBmdyb3VwcxIZCghoYXNfbW9yZRgCIAEoCFIHaGFz'
    'TW9yZQ==');

@$core.Deprecated('Use deleteConversationReqDescriptor instead')
const DeleteConversationReq$json = {
  '1': 'DeleteConversationReq',
  '2': [
    {'1': 'conversation_id', '3': 1, '4': 1, '5': 9, '10': 'conversationId'},
  ],
};

/// Descriptor for `DeleteConversationReq`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List deleteConversationReqDescriptor = $convert.base64Decode(
    'ChVEZWxldGVDb252ZXJzYXRpb25SZXESJwoPY29udmVyc2F0aW9uX2lkGAEgASgJUg5jb252ZX'
    'JzYXRpb25JZA==');

@$core.Deprecated('Use createPrivateConversationReqDescriptor instead')
const CreatePrivateConversationReq$json = {
  '1': 'CreatePrivateConversationReq',
  '2': [
    {'1': 'uid', '3': 1, '4': 1, '5': 3, '10': 'uid'},
  ],
};

/// Descriptor for `CreatePrivateConversationReq`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List createPrivateConversationReqDescriptor =
    $convert.base64Decode(
        'ChxDcmVhdGVQcml2YXRlQ29udmVyc2F0aW9uUmVxEhAKA3VpZBgBIAEoA1IDdWlk');

@$core.Deprecated('Use createPrivateConversationRespDescriptor instead')
const CreatePrivateConversationResp$json = {
  '1': 'CreatePrivateConversationResp',
  '2': [
    {'1': 'conversation_id', '3': 1, '4': 1, '5': 9, '10': 'conversationId'},
  ],
};

/// Descriptor for `CreatePrivateConversationResp`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List createPrivateConversationRespDescriptor =
    $convert.base64Decode(
        'Ch1DcmVhdGVQcml2YXRlQ29udmVyc2F0aW9uUmVzcBInCg9jb252ZXJzYXRpb25faWQYASABKA'
        'lSDmNvbnZlcnNhdGlvbklk');
