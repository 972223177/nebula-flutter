// This is a generated file - do not edit.
//
// Generated from nebula/chat/chat.proto.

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

@$core.Deprecated('Use sendMessageReqDescriptor instead')
const SendMessageReq$json = {
  '1': 'SendMessageReq',
  '2': [
    {'1': 'conversation_id', '3': 1, '4': 1, '5': 9, '10': 'conversationId'},
    {
      '1': 'message_type',
      '3': 2,
      '4': 1,
      '5': 14,
      '6': '.com.nebula.chat.ChatContentType',
      '10': 'messageType'
    },
    {'1': 'content', '3': 3, '4': 1, '5': 9, '10': 'content'},
    {'1': 'payload', '3': 4, '4': 1, '5': 12, '10': 'payload'},
    {'1': 'client_ts', '3': 5, '4': 1, '5': 3, '10': 'clientTs'},
    {'1': 'client_message_id', '3': 6, '4': 1, '5': 9, '10': 'clientMessageId'},
    {'1': 'target_uid', '3': 7, '4': 1, '5': 3, '10': 'targetUid'},
  ],
};

/// Descriptor for `SendMessageReq`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List sendMessageReqDescriptor = $convert.base64Decode(
    'Cg5TZW5kTWVzc2FnZVJlcRInCg9jb252ZXJzYXRpb25faWQYASABKAlSDmNvbnZlcnNhdGlvbk'
    'lkEkMKDG1lc3NhZ2VfdHlwZRgCIAEoDjIgLmNvbS5uZWJ1bGEuY2hhdC5DaGF0Q29udGVudFR5'
    'cGVSC21lc3NhZ2VUeXBlEhgKB2NvbnRlbnQYAyABKAlSB2NvbnRlbnQSGAoHcGF5bG9hZBgEIA'
    'EoDFIHcGF5bG9hZBIbCgljbGllbnRfdHMYBSABKANSCGNsaWVudFRzEioKEWNsaWVudF9tZXNz'
    'YWdlX2lkGAYgASgJUg9jbGllbnRNZXNzYWdlSWQSHQoKdGFyZ2V0X3VpZBgHIAEoA1IJdGFyZ2'
    'V0VWlk');

@$core.Deprecated('Use sendMessageRespDescriptor instead')
const SendMessageResp$json = {
  '1': 'SendMessageResp',
  '2': [
    {'1': 'msg_id', '3': 1, '4': 1, '5': 3, '10': 'msgId'},
    {'1': 'server_ts', '3': 2, '4': 1, '5': 3, '10': 'serverTs'},
    {'1': 'seq', '3': 3, '4': 1, '5': 3, '10': 'seq'},
    {'1': 'conversation_id', '3': 4, '4': 1, '5': 9, '10': 'conversationId'},
    {
      '1': 'conversation',
      '3': 5,
      '4': 1,
      '5': 11,
      '6': '.com.nebula.chat.conversation.ConversationBrief',
      '9': 0,
      '10': 'conversation',
      '17': true
    },
  ],
  '8': [
    {'1': '_conversation'},
  ],
};

/// Descriptor for `SendMessageResp`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List sendMessageRespDescriptor = $convert.base64Decode(
    'Cg9TZW5kTWVzc2FnZVJlc3ASFQoGbXNnX2lkGAEgASgDUgVtc2dJZBIbCglzZXJ2ZXJfdHMYAi'
    'ABKANSCHNlcnZlclRzEhAKA3NlcRgDIAEoA1IDc2VxEicKD2NvbnZlcnNhdGlvbl9pZBgEIAEo'
    'CVIOY29udmVyc2F0aW9uSWQSWAoMY29udmVyc2F0aW9uGAUgASgLMi8uY29tLm5lYnVsYS5jaG'
    'F0LmNvbnZlcnNhdGlvbi5Db252ZXJzYXRpb25CcmllZkgAUgxjb252ZXJzYXRpb26IAQFCDwoN'
    'X2NvbnZlcnNhdGlvbg==');
