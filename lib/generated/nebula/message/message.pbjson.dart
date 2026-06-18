// This is a generated file - do not edit.
//
// Generated from nebula/message/message.proto.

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

@$core.Deprecated('Use pullMessagesReqDescriptor instead')
const PullMessagesReq$json = {
  '1': 'PullMessagesReq',
  '2': [
    {'1': 'conversation_id', '3': 1, '4': 1, '5': 9, '10': 'conversationId'},
    {'1': 'cursor', '3': 2, '4': 1, '5': 3, '10': 'cursor'},
    {'1': 'limit', '3': 3, '4': 1, '5': 5, '10': 'limit'},
    {'1': 'direction', '3': 4, '4': 1, '5': 9, '10': 'direction'},
  ],
};

/// Descriptor for `PullMessagesReq`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List pullMessagesReqDescriptor = $convert.base64Decode(
    'Cg9QdWxsTWVzc2FnZXNSZXESJwoPY29udmVyc2F0aW9uX2lkGAEgASgJUg5jb252ZXJzYXRpb2'
    '5JZBIWCgZjdXJzb3IYAiABKANSBmN1cnNvchIUCgVsaW1pdBgDIAEoBVIFbGltaXQSHAoJZGly'
    'ZWN0aW9uGAQgASgJUglkaXJlY3Rpb24=');

@$core.Deprecated('Use pullMessagesRespDescriptor instead')
const PullMessagesResp$json = {
  '1': 'PullMessagesResp',
  '2': [
    {
      '1': 'messages',
      '3': 1,
      '4': 3,
      '5': 11,
      '6': '.com.nebula.chat.message.ChatMessage',
      '10': 'messages'
    },
    {'1': 'has_more', '3': 2, '4': 1, '5': 8, '10': 'hasMore'},
  ],
};

/// Descriptor for `PullMessagesResp`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List pullMessagesRespDescriptor = $convert.base64Decode(
    'ChBQdWxsTWVzc2FnZXNSZXNwEkAKCG1lc3NhZ2VzGAEgAygLMiQuY29tLm5lYnVsYS5jaGF0Lm'
    '1lc3NhZ2UuQ2hhdE1lc3NhZ2VSCG1lc3NhZ2VzEhkKCGhhc19tb3JlGAIgASgIUgdoYXNNb3Jl');

@$core.Deprecated('Use chatMessageDescriptor instead')
const ChatMessage$json = {
  '1': 'ChatMessage',
  '2': [
    {'1': 'msg_id', '3': 1, '4': 1, '5': 3, '10': 'msgId'},
    {'1': 'conversation_id', '3': 2, '4': 1, '5': 9, '10': 'conversationId'},
    {'1': 'sender_uid', '3': 3, '4': 1, '5': 3, '10': 'senderUid'},
    {'1': 'receiver_uid', '3': 11, '4': 1, '5': 3, '10': 'receiverUid'},
    {
      '1': 'message_type',
      '3': 6,
      '4': 1,
      '5': 14,
      '6': '.com.nebula.chat.ChatContentType',
      '10': 'messageType'
    },
    {'1': 'content', '3': 7, '4': 1, '5': 9, '10': 'content'},
    {'1': 'payload', '3': 8, '4': 1, '5': 12, '10': 'payload'},
    {'1': 'client_ts', '3': 9, '4': 1, '5': 3, '10': 'clientTs'},
    {'1': 'server_ts', '3': 10, '4': 1, '5': 3, '10': 'serverTs'},
  ],
};

/// Descriptor for `ChatMessage`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List chatMessageDescriptor = $convert.base64Decode(
    'CgtDaGF0TWVzc2FnZRIVCgZtc2dfaWQYASABKANSBW1zZ0lkEicKD2NvbnZlcnNhdGlvbl9pZB'
    'gCIAEoCVIOY29udmVyc2F0aW9uSWQSHQoKc2VuZGVyX3VpZBgDIAEoA1IJc2VuZGVyVWlkEiEK'
    'DHJlY2VpdmVyX3VpZBgLIAEoA1ILcmVjZWl2ZXJVaWQSQwoMbWVzc2FnZV90eXBlGAYgASgOMi'
    'AuY29tLm5lYnVsYS5jaGF0LkNoYXRDb250ZW50VHlwZVILbWVzc2FnZVR5cGUSGAoHY29udGVu'
    'dBgHIAEoCVIHY29udGVudBIYCgdwYXlsb2FkGAggASgMUgdwYXlsb2FkEhsKCWNsaWVudF90cx'
    'gJIAEoA1IIY2xpZW50VHMSGwoJc2VydmVyX3RzGAogASgDUghzZXJ2ZXJUcw==');

@$core.Deprecated('Use readReportReqDescriptor instead')
const ReadReportReq$json = {
  '1': 'ReadReportReq',
  '2': [
    {'1': 'conversation_id', '3': 1, '4': 1, '5': 9, '10': 'conversationId'},
    {'1': 'last_read_msg_id', '3': 2, '4': 1, '5': 3, '10': 'lastReadMsgId'},
  ],
};

/// Descriptor for `ReadReportReq`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List readReportReqDescriptor = $convert.base64Decode(
    'Cg1SZWFkUmVwb3J0UmVxEicKD2NvbnZlcnNhdGlvbl9pZBgBIAEoCVIOY29udmVyc2F0aW9uSW'
    'QSJwoQbGFzdF9yZWFkX21zZ19pZBgCIAEoA1INbGFzdFJlYWRNc2dJZA==');

@$core.Deprecated('Use readReceiptPayloadDescriptor instead')
const ReadReceiptPayload$json = {
  '1': 'ReadReceiptPayload',
  '2': [
    {'1': 'conversation_id', '3': 1, '4': 1, '5': 9, '10': 'conversationId'},
    {'1': 'reader_uid', '3': 2, '4': 1, '5': 3, '10': 'readerUid'},
    {'1': 'msg_id', '3': 3, '4': 1, '5': 3, '10': 'msgId'},
  ],
};

/// Descriptor for `ReadReceiptPayload`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List readReceiptPayloadDescriptor = $convert.base64Decode(
    'ChJSZWFkUmVjZWlwdFBheWxvYWQSJwoPY29udmVyc2F0aW9uX2lkGAEgASgJUg5jb252ZXJzYX'
    'Rpb25JZBIdCgpyZWFkZXJfdWlkGAIgASgDUglyZWFkZXJVaWQSFQoGbXNnX2lkGAMgASgDUgVt'
    'c2dJZA==');

@$core.Deprecated('Use deliveryAckPayloadDescriptor instead')
const DeliveryAckPayload$json = {
  '1': 'DeliveryAckPayload',
  '2': [
    {'1': 'msg_id', '3': 1, '4': 1, '5': 3, '10': 'msgId'},
    {'1': 'conversation_id', '3': 2, '4': 1, '5': 9, '10': 'conversationId'},
  ],
};

/// Descriptor for `DeliveryAckPayload`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List deliveryAckPayloadDescriptor = $convert.base64Decode(
    'ChJEZWxpdmVyeUFja1BheWxvYWQSFQoGbXNnX2lkGAEgASgDUgVtc2dJZBInCg9jb252ZXJzYX'
    'Rpb25faWQYAiABKAlSDmNvbnZlcnNhdGlvbklk');

@$core.Deprecated('Use messageSeqReqDescriptor instead')
const MessageSeqReq$json = {
  '1': 'MessageSeqReq',
  '2': [
    {'1': 'conversation_id', '3': 1, '4': 1, '5': 9, '10': 'conversationId'},
  ],
};

/// Descriptor for `MessageSeqReq`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List messageSeqReqDescriptor = $convert.base64Decode(
    'Cg1NZXNzYWdlU2VxUmVxEicKD2NvbnZlcnNhdGlvbl9pZBgBIAEoCVIOY29udmVyc2F0aW9uSW'
    'Q=');

@$core.Deprecated('Use messageSeqRespDescriptor instead')
const MessageSeqResp$json = {
  '1': 'MessageSeqResp',
  '2': [
    {'1': 'seq', '3': 1, '4': 1, '5': 3, '10': 'seq'},
  ],
};

/// Descriptor for `MessageSeqResp`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List messageSeqRespDescriptor =
    $convert.base64Decode('Cg5NZXNzYWdlU2VxUmVzcBIQCgNzZXEYASABKANSA3NlcQ==');
