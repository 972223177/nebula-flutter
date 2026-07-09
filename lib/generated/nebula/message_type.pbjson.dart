// This is a generated file - do not edit.
//
// Generated from nebula/message_type.proto.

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

@$core.Deprecated('Use chatContentTypeDescriptor instead')
const ChatContentType$json = {
  '1': 'ChatContentType',
  '2': [
    {'1': 'TEXT', '2': 0},
    {'1': 'TEXT_AND_IMAGE', '2': 1},
  ],
};

/// Descriptor for `ChatContentType`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List chatContentTypeDescriptor = $convert.base64Decode(
    'Cg9DaGF0Q29udGVudFR5cGUSCAoEVEVYVBAAEhIKDlRFWFRfQU5EX0lNQUdFEAE=');

@$core.Deprecated('Use pushEventTypeDescriptor instead')
const PushEventType$json = {
  '1': 'PushEventType',
  '2': [
    {'1': 'PUSH_EVENT_UNSPECIFIED', '2': 0},
    {'1': 'CHAT_MESSAGE', '2': 1},
    {'1': 'FRIEND_REQUEST', '2': 2},
    {'1': 'FRIEND_ACCEPTED', '2': 3},
    {'1': 'LOGOUT', '2': 4},
    {'1': 'GROUP_CREATED', '2': 5},
    {'1': 'GROUP_INVITED', '2': 6},
    {'1': 'GROUP_DISSOLVED', '2': 7},
    {'1': 'GROUP_UPDATED', '2': 8},
    {'1': 'MEMBER_JOINED', '2': 9},
    {'1': 'MEMBER_LEFT', '2': 10},
    {'1': 'MEMBER_KICKED', '2': 11},
    {'1': 'READ_RECEIPT', '2': 12},
    {'1': 'DELIVERY_ACK', '2': 13},
    {'1': 'STATUS_CHANGED', '2': 14},
    {'1': 'DISCONNECT', '2': 15},
    {'1': 'SENSITIVE_WORD_UPDATED', '2': 16},
  ],
};

/// Descriptor for `PushEventType`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List pushEventTypeDescriptor = $convert.base64Decode(
    'Cg1QdXNoRXZlbnRUeXBlEhoKFlBVU0hfRVZFTlRfVU5TUEVDSUZJRUQQABIQCgxDSEFUX01FU1'
    'NBR0UQARISCg5GUklFTkRfUkVRVUVTVBACEhMKD0ZSSUVORF9BQ0NFUFRFRBADEgoKBkxPR09V'
    'VBAEEhEKDUdST1VQX0NSRUFURUQQBRIRCg1HUk9VUF9JTlZJVEVEEAYSEwoPR1JPVVBfRElTU0'
    '9MVkVEEAcSEQoNR1JPVVBfVVBEQVRFRBAIEhEKDU1FTUJFUl9KT0lORUQQCRIPCgtNRU1CRVJf'
    'TEVGVBAKEhEKDU1FTUJFUl9LSUNLRUQQCxIQCgxSRUFEX1JFQ0VJUFQQDBIQCgxERUxJVkVSWV'
    '9BQ0sQDRISCg5TVEFUVVNfQ0hBTkdFRBAOEg4KCkRJU0NPTk5FQ1QQDxIaChZTRU5TSVRJVkVf'
    'V09SRF9VUERBVEVEEBA=');
