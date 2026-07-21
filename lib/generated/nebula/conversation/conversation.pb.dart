// This is a generated file - do not edit.
//
// Generated from nebula/conversation/conversation.proto.

// @dart = 3.3

// ignore_for_file: annotate_overrides, camel_case_types, comment_references
// ignore_for_file: constant_identifier_names
// ignore_for_file: curly_braces_in_flow_control_structures
// ignore_for_file: deprecated_member_use_from_same_package, library_prefixes
// ignore_for_file: non_constant_identifier_names, prefer_relative_imports

import 'dart:core' as $core;

import 'package:fixnum/fixnum.dart' as $fixnum;
import 'package:protobuf/protobuf.dart' as $pb;

import '../group/group.pb.dart' as $0;
import 'conversation.pbenum.dart';

export 'package:protobuf/protobuf.dart' show GeneratedMessageGenericExtensions;

export 'conversation.pbenum.dart';

/// ---- conversation/list ----
/// 获取会话列表请求
class ConvListReq extends $pb.GeneratedMessage {
  factory ConvListReq({
    $core.int? limit,
    $fixnum.Int64? cursor,
  }) {
    final result = create();
    if (limit != null) result.limit = limit;
    if (cursor != null) result.cursor = cursor;
    return result;
  }

  ConvListReq._();

  factory ConvListReq.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory ConvListReq.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ConvListReq',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.conversation'),
      createEmptyInstance: create)
    ..aI(1, _omitFieldNames ? '' : 'limit')
    ..aInt64(2, _omitFieldNames ? '' : 'cursor')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ConvListReq clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ConvListReq copyWith(void Function(ConvListReq) updates) =>
      super.copyWith((message) => updates(message as ConvListReq))
          as ConvListReq;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static ConvListReq create() => ConvListReq._();
  @$core.override
  ConvListReq createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static ConvListReq getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<ConvListReq>(create);
  static ConvListReq? _defaultInstance;

  @$pb.TagNumber(1)
  $core.int get limit => $_getIZ(0);
  @$pb.TagNumber(1)
  set limit($core.int value) => $_setSignedInt32(0, value);
  @$pb.TagNumber(1)
  $core.bool hasLimit() => $_has(0);
  @$pb.TagNumber(1)
  void clearLimit() => $_clearField(1);

  @$pb.TagNumber(2)
  $fixnum.Int64 get cursor => $_getI64(1);
  @$pb.TagNumber(2)
  set cursor($fixnum.Int64 value) => $_setInt64(1, value);
  @$pb.TagNumber(2)
  $core.bool hasCursor() => $_has(1);
  @$pb.TagNumber(2)
  void clearCursor() => $_clearField(2);
}

/// 获取会话列表响应
class ConvListResp extends $pb.GeneratedMessage {
  factory ConvListResp({
    $core.Iterable<ConversationBrief>? conversations,
    $core.bool? hasMore,
  }) {
    final result = create();
    if (conversations != null) result.conversations.addAll(conversations);
    if (hasMore != null) result.hasMore = hasMore;
    return result;
  }

  ConvListResp._();

  factory ConvListResp.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory ConvListResp.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ConvListResp',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.conversation'),
      createEmptyInstance: create)
    ..pPM<ConversationBrief>(1, _omitFieldNames ? '' : 'conversations',
        subBuilder: ConversationBrief.create)
    ..aOB(2, _omitFieldNames ? '' : 'hasMore')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ConvListResp clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ConvListResp copyWith(void Function(ConvListResp) updates) =>
      super.copyWith((message) => updates(message as ConvListResp))
          as ConvListResp;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static ConvListResp create() => ConvListResp._();
  @$core.override
  ConvListResp createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static ConvListResp getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<ConvListResp>(create);
  static ConvListResp? _defaultInstance;

  @$pb.TagNumber(1)
  $pb.PbList<ConversationBrief> get conversations => $_getList(0);

  @$pb.TagNumber(2)
  $core.bool get hasMore => $_getBF(1);
  @$pb.TagNumber(2)
  set hasMore($core.bool value) => $_setBool(1, value);
  @$pb.TagNumber(2)
  $core.bool hasHasMore() => $_has(1);
  @$pb.TagNumber(2)
  void clearHasMore() => $_clearField(2);
}

/// ---- conversation/create_group ----
/// 创建群聊请求
class CreateGroupReq extends $pb.GeneratedMessage {
  factory CreateGroupReq({
    $core.String? name,
    $core.Iterable<$fixnum.Int64>? memberUids,
  }) {
    final result = create();
    if (name != null) result.name = name;
    if (memberUids != null) result.memberUids.addAll(memberUids);
    return result;
  }

  CreateGroupReq._();

  factory CreateGroupReq.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory CreateGroupReq.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'CreateGroupReq',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.conversation'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'name')
    ..p<$fixnum.Int64>(
        2, _omitFieldNames ? '' : 'memberUids', $pb.PbFieldType.K6)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  CreateGroupReq clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  CreateGroupReq copyWith(void Function(CreateGroupReq) updates) =>
      super.copyWith((message) => updates(message as CreateGroupReq))
          as CreateGroupReq;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static CreateGroupReq create() => CreateGroupReq._();
  @$core.override
  CreateGroupReq createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static CreateGroupReq getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<CreateGroupReq>(create);
  static CreateGroupReq? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get name => $_getSZ(0);
  @$pb.TagNumber(1)
  set name($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasName() => $_has(0);
  @$pb.TagNumber(1)
  void clearName() => $_clearField(1);

  @$pb.TagNumber(2)
  $pb.PbList<$fixnum.Int64> get memberUids => $_getList(1);
}

/// 创建群聊响应
class CreateGroupResp extends $pb.GeneratedMessage {
  factory CreateGroupResp({
    $core.String? conversationId,
    $core.String? name,
  }) {
    final result = create();
    if (conversationId != null) result.conversationId = conversationId;
    if (name != null) result.name = name;
    return result;
  }

  CreateGroupResp._();

  factory CreateGroupResp.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory CreateGroupResp.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'CreateGroupResp',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.conversation'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'conversationId')
    ..aOS(2, _omitFieldNames ? '' : 'name')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  CreateGroupResp clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  CreateGroupResp copyWith(void Function(CreateGroupResp) updates) =>
      super.copyWith((message) => updates(message as CreateGroupResp))
          as CreateGroupResp;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static CreateGroupResp create() => CreateGroupResp._();
  @$core.override
  CreateGroupResp createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static CreateGroupResp getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<CreateGroupResp>(create);
  static CreateGroupResp? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get conversationId => $_getSZ(0);
  @$pb.TagNumber(1)
  set conversationId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasConversationId() => $_has(0);
  @$pb.TagNumber(1)
  void clearConversationId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get name => $_getSZ(1);
  @$pb.TagNumber(2)
  set name($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasName() => $_has(1);
  @$pb.TagNumber(2)
  void clearName() => $_clearField(2);
}

/// ---- conversation/invite_member ----
/// 邀请成员加入群聊
/// 此接口响应不包含业务数据（无 result 字段），仅通过 Response.code 和 Response.msg 表示操作结果
class InviteMemberReq extends $pb.GeneratedMessage {
  factory InviteMemberReq({
    $core.String? conversationId,
    $core.Iterable<$fixnum.Int64>? uids,
  }) {
    final result = create();
    if (conversationId != null) result.conversationId = conversationId;
    if (uids != null) result.uids.addAll(uids);
    return result;
  }

  InviteMemberReq._();

  factory InviteMemberReq.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory InviteMemberReq.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'InviteMemberReq',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.conversation'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'conversationId')
    ..p<$fixnum.Int64>(2, _omitFieldNames ? '' : 'uids', $pb.PbFieldType.K6)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  InviteMemberReq clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  InviteMemberReq copyWith(void Function(InviteMemberReq) updates) =>
      super.copyWith((message) => updates(message as InviteMemberReq))
          as InviteMemberReq;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static InviteMemberReq create() => InviteMemberReq._();
  @$core.override
  InviteMemberReq createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static InviteMemberReq getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<InviteMemberReq>(create);
  static InviteMemberReq? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get conversationId => $_getSZ(0);
  @$pb.TagNumber(1)
  set conversationId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasConversationId() => $_has(0);
  @$pb.TagNumber(1)
  void clearConversationId() => $_clearField(1);

  @$pb.TagNumber(2)
  $pb.PbList<$fixnum.Int64> get uids => $_getList(1);
}

/// ---- conversation/leave_group ----
/// 主动退出群聊
/// 此接口响应不包含业务数据（无 result 字段），仅通过 Response.code 和 Response.msg 表示操作结果
class LeaveGroupReq extends $pb.GeneratedMessage {
  factory LeaveGroupReq({
    $core.String? conversationId,
  }) {
    final result = create();
    if (conversationId != null) result.conversationId = conversationId;
    return result;
  }

  LeaveGroupReq._();

  factory LeaveGroupReq.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory LeaveGroupReq.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'LeaveGroupReq',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.conversation'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'conversationId')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  LeaveGroupReq clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  LeaveGroupReq copyWith(void Function(LeaveGroupReq) updates) =>
      super.copyWith((message) => updates(message as LeaveGroupReq))
          as LeaveGroupReq;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static LeaveGroupReq create() => LeaveGroupReq._();
  @$core.override
  LeaveGroupReq createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static LeaveGroupReq getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<LeaveGroupReq>(create);
  static LeaveGroupReq? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get conversationId => $_getSZ(0);
  @$pb.TagNumber(1)
  set conversationId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasConversationId() => $_has(0);
  @$pb.TagNumber(1)
  void clearConversationId() => $_clearField(1);
}

/// ---- conversation/kick_member ----
/// 踢出群成员
/// 此接口响应不包含业务数据（无 result 字段），仅通过 Response.code 和 Response.msg 表示操作结果
class KickMemberReq extends $pb.GeneratedMessage {
  factory KickMemberReq({
    $core.String? conversationId,
    $fixnum.Int64? uid,
  }) {
    final result = create();
    if (conversationId != null) result.conversationId = conversationId;
    if (uid != null) result.uid = uid;
    return result;
  }

  KickMemberReq._();

  factory KickMemberReq.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory KickMemberReq.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'KickMemberReq',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.conversation'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'conversationId')
    ..aInt64(2, _omitFieldNames ? '' : 'uid')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  KickMemberReq clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  KickMemberReq copyWith(void Function(KickMemberReq) updates) =>
      super.copyWith((message) => updates(message as KickMemberReq))
          as KickMemberReq;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static KickMemberReq create() => KickMemberReq._();
  @$core.override
  KickMemberReq createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static KickMemberReq getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<KickMemberReq>(create);
  static KickMemberReq? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get conversationId => $_getSZ(0);
  @$pb.TagNumber(1)
  set conversationId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasConversationId() => $_has(0);
  @$pb.TagNumber(1)
  void clearConversationId() => $_clearField(1);

  @$pb.TagNumber(2)
  $fixnum.Int64 get uid => $_getI64(1);
  @$pb.TagNumber(2)
  set uid($fixnum.Int64 value) => $_setInt64(1, value);
  @$pb.TagNumber(2)
  $core.bool hasUid() => $_has(1);
  @$pb.TagNumber(2)
  void clearUid() => $_clearField(2);
}

/// ---- conversation/edit_group_info ----
/// 编辑群资料（名称/头像）
/// 此接口响应不包含业务数据（无 result 字段），仅通过 Response.code 和 Response.msg 表示操作结果
class EditGroupReq extends $pb.GeneratedMessage {
  factory EditGroupReq({
    $core.String? conversationId,
    $core.String? name,
    $core.String? avatarUrl,
  }) {
    final result = create();
    if (conversationId != null) result.conversationId = conversationId;
    if (name != null) result.name = name;
    if (avatarUrl != null) result.avatarUrl = avatarUrl;
    return result;
  }

  EditGroupReq._();

  factory EditGroupReq.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory EditGroupReq.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'EditGroupReq',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.conversation'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'conversationId')
    ..aOS(2, _omitFieldNames ? '' : 'name')
    ..aOS(3, _omitFieldNames ? '' : 'avatarUrl')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  EditGroupReq clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  EditGroupReq copyWith(void Function(EditGroupReq) updates) =>
      super.copyWith((message) => updates(message as EditGroupReq))
          as EditGroupReq;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static EditGroupReq create() => EditGroupReq._();
  @$core.override
  EditGroupReq createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static EditGroupReq getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<EditGroupReq>(create);
  static EditGroupReq? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get conversationId => $_getSZ(0);
  @$pb.TagNumber(1)
  set conversationId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasConversationId() => $_has(0);
  @$pb.TagNumber(1)
  void clearConversationId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get name => $_getSZ(1);
  @$pb.TagNumber(2)
  set name($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasName() => $_has(1);
  @$pb.TagNumber(2)
  void clearName() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get avatarUrl => $_getSZ(2);
  @$pb.TagNumber(3)
  set avatarUrl($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasAvatarUrl() => $_has(2);
  @$pb.TagNumber(3)
  void clearAvatarUrl() => $_clearField(3);
}

/// ---- conversation/group_members ----
/// 获取群成员列表
class GroupMembersReq extends $pb.GeneratedMessage {
  factory GroupMembersReq({
    $core.String? conversationId,
  }) {
    final result = create();
    if (conversationId != null) result.conversationId = conversationId;
    return result;
  }

  GroupMembersReq._();

  factory GroupMembersReq.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory GroupMembersReq.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'GroupMembersReq',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.conversation'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'conversationId')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GroupMembersReq clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GroupMembersReq copyWith(void Function(GroupMembersReq) updates) =>
      super.copyWith((message) => updates(message as GroupMembersReq))
          as GroupMembersReq;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static GroupMembersReq create() => GroupMembersReq._();
  @$core.override
  GroupMembersReq createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static GroupMembersReq getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<GroupMembersReq>(create);
  static GroupMembersReq? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get conversationId => $_getSZ(0);
  @$pb.TagNumber(1)
  set conversationId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasConversationId() => $_has(0);
  @$pb.TagNumber(1)
  void clearConversationId() => $_clearField(1);
}

/// 获取群成员列表响应
class GroupMembersResp extends $pb.GeneratedMessage {
  factory GroupMembersResp({
    $core.Iterable<$0.GroupMember>? members,
  }) {
    final result = create();
    if (members != null) result.members.addAll(members);
    return result;
  }

  GroupMembersResp._();

  factory GroupMembersResp.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory GroupMembersResp.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'GroupMembersResp',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.conversation'),
      createEmptyInstance: create)
    ..pPM<$0.GroupMember>(1, _omitFieldNames ? '' : 'members',
        subBuilder: $0.GroupMember.create)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GroupMembersResp clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GroupMembersResp copyWith(void Function(GroupMembersResp) updates) =>
      super.copyWith((message) => updates(message as GroupMembersResp))
          as GroupMembersResp;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static GroupMembersResp create() => GroupMembersResp._();
  @$core.override
  GroupMembersResp createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static GroupMembersResp getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<GroupMembersResp>(create);
  static GroupMembersResp? _defaultInstance;

  @$pb.TagNumber(1)
  $pb.PbList<$0.GroupMember> get members => $_getList(0);
}

/// 会话简要信息
/// 未读数由客户端根据 last_read_msg_id 自行计算
class ConversationBrief extends $pb.GeneratedMessage {
  factory ConversationBrief({
    $core.String? conversationId,
    ConversationType? type,
    $core.String? name,
    $core.String? avatarUrl,
    $fixnum.Int64? lastMessageId,
    $core.String? lastMessagePreview,
    $fixnum.Int64? lastMessageTs,
    $fixnum.Int64? lastUpdatedAt,
    $fixnum.Int64? lastReadMsgId,
  }) {
    final result = create();
    if (conversationId != null) result.conversationId = conversationId;
    if (type != null) result.type = type;
    if (name != null) result.name = name;
    if (avatarUrl != null) result.avatarUrl = avatarUrl;
    if (lastMessageId != null) result.lastMessageId = lastMessageId;
    if (lastMessagePreview != null)
      result.lastMessagePreview = lastMessagePreview;
    if (lastMessageTs != null) result.lastMessageTs = lastMessageTs;
    if (lastUpdatedAt != null) result.lastUpdatedAt = lastUpdatedAt;
    if (lastReadMsgId != null) result.lastReadMsgId = lastReadMsgId;
    return result;
  }

  ConversationBrief._();

  factory ConversationBrief.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory ConversationBrief.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ConversationBrief',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.conversation'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'conversationId')
    ..aE<ConversationType>(2, _omitFieldNames ? '' : 'type',
        enumValues: ConversationType.values)
    ..aOS(3, _omitFieldNames ? '' : 'name')
    ..aOS(4, _omitFieldNames ? '' : 'avatarUrl')
    ..aInt64(5, _omitFieldNames ? '' : 'lastMessageId')
    ..aOS(6, _omitFieldNames ? '' : 'lastMessagePreview')
    ..aInt64(7, _omitFieldNames ? '' : 'lastMessageTs')
    ..aInt64(8, _omitFieldNames ? '' : 'lastUpdatedAt')
    ..aInt64(9, _omitFieldNames ? '' : 'lastReadMsgId')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ConversationBrief clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ConversationBrief copyWith(void Function(ConversationBrief) updates) =>
      super.copyWith((message) => updates(message as ConversationBrief))
          as ConversationBrief;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static ConversationBrief create() => ConversationBrief._();
  @$core.override
  ConversationBrief createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static ConversationBrief getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<ConversationBrief>(create);
  static ConversationBrief? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get conversationId => $_getSZ(0);
  @$pb.TagNumber(1)
  set conversationId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasConversationId() => $_has(0);
  @$pb.TagNumber(1)
  void clearConversationId() => $_clearField(1);

  @$pb.TagNumber(2)
  ConversationType get type => $_getN(1);
  @$pb.TagNumber(2)
  set type(ConversationType value) => $_setField(2, value);
  @$pb.TagNumber(2)
  $core.bool hasType() => $_has(1);
  @$pb.TagNumber(2)
  void clearType() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get name => $_getSZ(2);
  @$pb.TagNumber(3)
  set name($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasName() => $_has(2);
  @$pb.TagNumber(3)
  void clearName() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.String get avatarUrl => $_getSZ(3);
  @$pb.TagNumber(4)
  set avatarUrl($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasAvatarUrl() => $_has(3);
  @$pb.TagNumber(4)
  void clearAvatarUrl() => $_clearField(4);

  @$pb.TagNumber(5)
  $fixnum.Int64 get lastMessageId => $_getI64(4);
  @$pb.TagNumber(5)
  set lastMessageId($fixnum.Int64 value) => $_setInt64(4, value);
  @$pb.TagNumber(5)
  $core.bool hasLastMessageId() => $_has(4);
  @$pb.TagNumber(5)
  void clearLastMessageId() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.String get lastMessagePreview => $_getSZ(5);
  @$pb.TagNumber(6)
  set lastMessagePreview($core.String value) => $_setString(5, value);
  @$pb.TagNumber(6)
  $core.bool hasLastMessagePreview() => $_has(5);
  @$pb.TagNumber(6)
  void clearLastMessagePreview() => $_clearField(6);

  @$pb.TagNumber(7)
  $fixnum.Int64 get lastMessageTs => $_getI64(6);
  @$pb.TagNumber(7)
  set lastMessageTs($fixnum.Int64 value) => $_setInt64(6, value);
  @$pb.TagNumber(7)
  $core.bool hasLastMessageTs() => $_has(6);
  @$pb.TagNumber(7)
  void clearLastMessageTs() => $_clearField(7);

  @$pb.TagNumber(8)
  $fixnum.Int64 get lastUpdatedAt => $_getI64(7);
  @$pb.TagNumber(8)
  set lastUpdatedAt($fixnum.Int64 value) => $_setInt64(7, value);
  @$pb.TagNumber(8)
  $core.bool hasLastUpdatedAt() => $_has(7);
  @$pb.TagNumber(8)
  void clearLastUpdatedAt() => $_clearField(8);

  @$pb.TagNumber(9)
  $fixnum.Int64 get lastReadMsgId => $_getI64(8);
  @$pb.TagNumber(9)
  set lastReadMsgId($fixnum.Int64 value) => $_setInt64(8, value);
  @$pb.TagNumber(9)
  $core.bool hasLastReadMsgId() => $_has(8);
  @$pb.TagNumber(9)
  void clearLastReadMsgId() => $_clearField(9);
}

/// 群创建通知
class GroupCreatedPayload extends $pb.GeneratedMessage {
  factory GroupCreatedPayload({
    $core.String? conversationId,
    $core.String? name,
    $fixnum.Int64? creatorUid,
  }) {
    final result = create();
    if (conversationId != null) result.conversationId = conversationId;
    if (name != null) result.name = name;
    if (creatorUid != null) result.creatorUid = creatorUid;
    return result;
  }

  GroupCreatedPayload._();

  factory GroupCreatedPayload.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory GroupCreatedPayload.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'GroupCreatedPayload',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.conversation'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'conversationId')
    ..aOS(2, _omitFieldNames ? '' : 'name')
    ..aInt64(3, _omitFieldNames ? '' : 'creatorUid')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GroupCreatedPayload clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GroupCreatedPayload copyWith(void Function(GroupCreatedPayload) updates) =>
      super.copyWith((message) => updates(message as GroupCreatedPayload))
          as GroupCreatedPayload;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static GroupCreatedPayload create() => GroupCreatedPayload._();
  @$core.override
  GroupCreatedPayload createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static GroupCreatedPayload getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<GroupCreatedPayload>(create);
  static GroupCreatedPayload? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get conversationId => $_getSZ(0);
  @$pb.TagNumber(1)
  set conversationId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasConversationId() => $_has(0);
  @$pb.TagNumber(1)
  void clearConversationId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get name => $_getSZ(1);
  @$pb.TagNumber(2)
  set name($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasName() => $_has(1);
  @$pb.TagNumber(2)
  void clearName() => $_clearField(2);

  @$pb.TagNumber(3)
  $fixnum.Int64 get creatorUid => $_getI64(2);
  @$pb.TagNumber(3)
  set creatorUid($fixnum.Int64 value) => $_setInt64(2, value);
  @$pb.TagNumber(3)
  $core.bool hasCreatorUid() => $_has(2);
  @$pb.TagNumber(3)
  void clearCreatorUid() => $_clearField(3);
}

/// 成员加入通知
class MemberJoinedPayload extends $pb.GeneratedMessage {
  factory MemberJoinedPayload({
    $core.String? conversationId,
    $core.Iterable<$fixnum.Int64>? uids,
    $fixnum.Int64? inviterUid,
  }) {
    final result = create();
    if (conversationId != null) result.conversationId = conversationId;
    if (uids != null) result.uids.addAll(uids);
    if (inviterUid != null) result.inviterUid = inviterUid;
    return result;
  }

  MemberJoinedPayload._();

  factory MemberJoinedPayload.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory MemberJoinedPayload.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'MemberJoinedPayload',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.conversation'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'conversationId')
    ..p<$fixnum.Int64>(2, _omitFieldNames ? '' : 'uids', $pb.PbFieldType.K6)
    ..aInt64(3, _omitFieldNames ? '' : 'inviterUid')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  MemberJoinedPayload clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  MemberJoinedPayload copyWith(void Function(MemberJoinedPayload) updates) =>
      super.copyWith((message) => updates(message as MemberJoinedPayload))
          as MemberJoinedPayload;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static MemberJoinedPayload create() => MemberJoinedPayload._();
  @$core.override
  MemberJoinedPayload createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static MemberJoinedPayload getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<MemberJoinedPayload>(create);
  static MemberJoinedPayload? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get conversationId => $_getSZ(0);
  @$pb.TagNumber(1)
  set conversationId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasConversationId() => $_has(0);
  @$pb.TagNumber(1)
  void clearConversationId() => $_clearField(1);

  @$pb.TagNumber(2)
  $pb.PbList<$fixnum.Int64> get uids => $_getList(1);

  @$pb.TagNumber(3)
  $fixnum.Int64 get inviterUid => $_getI64(2);
  @$pb.TagNumber(3)
  set inviterUid($fixnum.Int64 value) => $_setInt64(2, value);
  @$pb.TagNumber(3)
  $core.bool hasInviterUid() => $_has(2);
  @$pb.TagNumber(3)
  void clearInviterUid() => $_clearField(3);
}

/// 成员退出通知
class MemberLeftPayload extends $pb.GeneratedMessage {
  factory MemberLeftPayload({
    $core.String? conversationId,
    $fixnum.Int64? uid,
  }) {
    final result = create();
    if (conversationId != null) result.conversationId = conversationId;
    if (uid != null) result.uid = uid;
    return result;
  }

  MemberLeftPayload._();

  factory MemberLeftPayload.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory MemberLeftPayload.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'MemberLeftPayload',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.conversation'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'conversationId')
    ..aInt64(2, _omitFieldNames ? '' : 'uid')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  MemberLeftPayload clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  MemberLeftPayload copyWith(void Function(MemberLeftPayload) updates) =>
      super.copyWith((message) => updates(message as MemberLeftPayload))
          as MemberLeftPayload;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static MemberLeftPayload create() => MemberLeftPayload._();
  @$core.override
  MemberLeftPayload createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static MemberLeftPayload getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<MemberLeftPayload>(create);
  static MemberLeftPayload? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get conversationId => $_getSZ(0);
  @$pb.TagNumber(1)
  set conversationId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasConversationId() => $_has(0);
  @$pb.TagNumber(1)
  void clearConversationId() => $_clearField(1);

  @$pb.TagNumber(2)
  $fixnum.Int64 get uid => $_getI64(1);
  @$pb.TagNumber(2)
  set uid($fixnum.Int64 value) => $_setInt64(1, value);
  @$pb.TagNumber(2)
  $core.bool hasUid() => $_has(1);
  @$pb.TagNumber(2)
  void clearUid() => $_clearField(2);
}

/// 成员被踢通知（推送给被踢者本人）
class MemberKickedPayload extends $pb.GeneratedMessage {
  factory MemberKickedPayload({
    $core.String? conversationId,
    $fixnum.Int64? uid,
  }) {
    final result = create();
    if (conversationId != null) result.conversationId = conversationId;
    if (uid != null) result.uid = uid;
    return result;
  }

  MemberKickedPayload._();

  factory MemberKickedPayload.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory MemberKickedPayload.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'MemberKickedPayload',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.conversation'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'conversationId')
    ..aInt64(2, _omitFieldNames ? '' : 'uid')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  MemberKickedPayload clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  MemberKickedPayload copyWith(void Function(MemberKickedPayload) updates) =>
      super.copyWith((message) => updates(message as MemberKickedPayload))
          as MemberKickedPayload;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static MemberKickedPayload create() => MemberKickedPayload._();
  @$core.override
  MemberKickedPayload createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static MemberKickedPayload getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<MemberKickedPayload>(create);
  static MemberKickedPayload? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get conversationId => $_getSZ(0);
  @$pb.TagNumber(1)
  set conversationId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasConversationId() => $_has(0);
  @$pb.TagNumber(1)
  void clearConversationId() => $_clearField(1);

  @$pb.TagNumber(2)
  $fixnum.Int64 get uid => $_getI64(1);
  @$pb.TagNumber(2)
  set uid($fixnum.Int64 value) => $_setInt64(1, value);
  @$pb.TagNumber(2)
  $core.bool hasUid() => $_has(1);
  @$pb.TagNumber(2)
  void clearUid() => $_clearField(2);
}

/// 群信息更新通知
class GroupUpdatedPayload extends $pb.GeneratedMessage {
  factory GroupUpdatedPayload({
    $core.String? conversationId,
    $core.String? name,
    $core.String? avatarUrl,
  }) {
    final result = create();
    if (conversationId != null) result.conversationId = conversationId;
    if (name != null) result.name = name;
    if (avatarUrl != null) result.avatarUrl = avatarUrl;
    return result;
  }

  GroupUpdatedPayload._();

  factory GroupUpdatedPayload.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory GroupUpdatedPayload.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'GroupUpdatedPayload',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.conversation'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'conversationId')
    ..aOS(2, _omitFieldNames ? '' : 'name')
    ..aOS(3, _omitFieldNames ? '' : 'avatarUrl')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GroupUpdatedPayload clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GroupUpdatedPayload copyWith(void Function(GroupUpdatedPayload) updates) =>
      super.copyWith((message) => updates(message as GroupUpdatedPayload))
          as GroupUpdatedPayload;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static GroupUpdatedPayload create() => GroupUpdatedPayload._();
  @$core.override
  GroupUpdatedPayload createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static GroupUpdatedPayload getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<GroupUpdatedPayload>(create);
  static GroupUpdatedPayload? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get conversationId => $_getSZ(0);
  @$pb.TagNumber(1)
  set conversationId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasConversationId() => $_has(0);
  @$pb.TagNumber(1)
  void clearConversationId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get name => $_getSZ(1);
  @$pb.TagNumber(2)
  set name($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasName() => $_has(1);
  @$pb.TagNumber(2)
  void clearName() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get avatarUrl => $_getSZ(2);
  @$pb.TagNumber(3)
  set avatarUrl($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasAvatarUrl() => $_has(2);
  @$pb.TagNumber(3)
  void clearAvatarUrl() => $_clearField(3);
}

/// 群邀请通知（推送给被邀请者）
class GroupInvitedPayload extends $pb.GeneratedMessage {
  factory GroupInvitedPayload({
    $core.String? conversationId,
    $core.String? name,
    $fixnum.Int64? inviterUid,
  }) {
    final result = create();
    if (conversationId != null) result.conversationId = conversationId;
    if (name != null) result.name = name;
    if (inviterUid != null) result.inviterUid = inviterUid;
    return result;
  }

  GroupInvitedPayload._();

  factory GroupInvitedPayload.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory GroupInvitedPayload.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'GroupInvitedPayload',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.conversation'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'conversationId')
    ..aOS(2, _omitFieldNames ? '' : 'name')
    ..aInt64(3, _omitFieldNames ? '' : 'inviterUid')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GroupInvitedPayload clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GroupInvitedPayload copyWith(void Function(GroupInvitedPayload) updates) =>
      super.copyWith((message) => updates(message as GroupInvitedPayload))
          as GroupInvitedPayload;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static GroupInvitedPayload create() => GroupInvitedPayload._();
  @$core.override
  GroupInvitedPayload createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static GroupInvitedPayload getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<GroupInvitedPayload>(create);
  static GroupInvitedPayload? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get conversationId => $_getSZ(0);
  @$pb.TagNumber(1)
  set conversationId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasConversationId() => $_has(0);
  @$pb.TagNumber(1)
  void clearConversationId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get name => $_getSZ(1);
  @$pb.TagNumber(2)
  set name($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasName() => $_has(1);
  @$pb.TagNumber(2)
  void clearName() => $_clearField(2);

  @$pb.TagNumber(3)
  $fixnum.Int64 get inviterUid => $_getI64(2);
  @$pb.TagNumber(3)
  set inviterUid($fixnum.Int64 value) => $_setInt64(2, value);
  @$pb.TagNumber(3)
  $core.bool hasInviterUid() => $_has(2);
  @$pb.TagNumber(3)
  void clearInviterUid() => $_clearField(3);
}

/// 群解散通知
class GroupDissolvedPayload extends $pb.GeneratedMessage {
  factory GroupDissolvedPayload({
    $core.String? conversationId,
  }) {
    final result = create();
    if (conversationId != null) result.conversationId = conversationId;
    return result;
  }

  GroupDissolvedPayload._();

  factory GroupDissolvedPayload.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory GroupDissolvedPayload.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'GroupDissolvedPayload',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.conversation'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'conversationId')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GroupDissolvedPayload clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GroupDissolvedPayload copyWith(
          void Function(GroupDissolvedPayload) updates) =>
      super.copyWith((message) => updates(message as GroupDissolvedPayload))
          as GroupDissolvedPayload;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static GroupDissolvedPayload create() => GroupDissolvedPayload._();
  @$core.override
  GroupDissolvedPayload createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static GroupDissolvedPayload getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<GroupDissolvedPayload>(create);
  static GroupDissolvedPayload? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get conversationId => $_getSZ(0);
  @$pb.TagNumber(1)
  set conversationId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasConversationId() => $_has(0);
  @$pb.TagNumber(1)
  void clearConversationId() => $_clearField(1);
}

class GroupListReq extends $pb.GeneratedMessage {
  factory GroupListReq({
    $core.int? limit,
    $fixnum.Int64? cursor,
  }) {
    final result = create();
    if (limit != null) result.limit = limit;
    if (cursor != null) result.cursor = cursor;
    return result;
  }

  GroupListReq._();

  factory GroupListReq.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory GroupListReq.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'GroupListReq',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.conversation'),
      createEmptyInstance: create)
    ..aI(1, _omitFieldNames ? '' : 'limit')
    ..aInt64(2, _omitFieldNames ? '' : 'cursor')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GroupListReq clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GroupListReq copyWith(void Function(GroupListReq) updates) =>
      super.copyWith((message) => updates(message as GroupListReq))
          as GroupListReq;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static GroupListReq create() => GroupListReq._();
  @$core.override
  GroupListReq createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static GroupListReq getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<GroupListReq>(create);
  static GroupListReq? _defaultInstance;

  @$pb.TagNumber(1)
  $core.int get limit => $_getIZ(0);
  @$pb.TagNumber(1)
  set limit($core.int value) => $_setSignedInt32(0, value);
  @$pb.TagNumber(1)
  $core.bool hasLimit() => $_has(0);
  @$pb.TagNumber(1)
  void clearLimit() => $_clearField(1);

  @$pb.TagNumber(2)
  $fixnum.Int64 get cursor => $_getI64(1);
  @$pb.TagNumber(2)
  set cursor($fixnum.Int64 value) => $_setInt64(1, value);
  @$pb.TagNumber(2)
  $core.bool hasCursor() => $_has(1);
  @$pb.TagNumber(2)
  void clearCursor() => $_clearField(2);
}

class GroupListResp extends $pb.GeneratedMessage {
  factory GroupListResp({
    $core.Iterable<ConversationBrief>? groups,
    $core.bool? hasMore,
  }) {
    final result = create();
    if (groups != null) result.groups.addAll(groups);
    if (hasMore != null) result.hasMore = hasMore;
    return result;
  }

  GroupListResp._();

  factory GroupListResp.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory GroupListResp.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'GroupListResp',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.conversation'),
      createEmptyInstance: create)
    ..pPM<ConversationBrief>(1, _omitFieldNames ? '' : 'groups',
        subBuilder: ConversationBrief.create)
    ..aOB(2, _omitFieldNames ? '' : 'hasMore')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GroupListResp clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GroupListResp copyWith(void Function(GroupListResp) updates) =>
      super.copyWith((message) => updates(message as GroupListResp))
          as GroupListResp;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static GroupListResp create() => GroupListResp._();
  @$core.override
  GroupListResp createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static GroupListResp getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<GroupListResp>(create);
  static GroupListResp? _defaultInstance;

  @$pb.TagNumber(1)
  $pb.PbList<ConversationBrief> get groups => $_getList(0);

  @$pb.TagNumber(2)
  $core.bool get hasMore => $_getBF(1);
  @$pb.TagNumber(2)
  set hasMore($core.bool value) => $_setBool(1, value);
  @$pb.TagNumber(2)
  $core.bool hasHasMore() => $_has(1);
  @$pb.TagNumber(2)
  void clearHasMore() => $_clearField(2);
}

/// ---- conversation/delete ----
/// 从会话列表删除会话（软删除当前用户的 member 记录）
/// 此接口响应不包含业务数据（无 result 字段），仅通过 Response.code 和 Response.msg 表示操作结果
class DeleteConversationReq extends $pb.GeneratedMessage {
  factory DeleteConversationReq({
    $core.String? conversationId,
  }) {
    final result = create();
    if (conversationId != null) result.conversationId = conversationId;
    return result;
  }

  DeleteConversationReq._();

  factory DeleteConversationReq.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory DeleteConversationReq.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'DeleteConversationReq',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.conversation'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'conversationId')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  DeleteConversationReq clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  DeleteConversationReq copyWith(
          void Function(DeleteConversationReq) updates) =>
      super.copyWith((message) => updates(message as DeleteConversationReq))
          as DeleteConversationReq;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static DeleteConversationReq create() => DeleteConversationReq._();
  @$core.override
  DeleteConversationReq createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static DeleteConversationReq getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<DeleteConversationReq>(create);
  static DeleteConversationReq? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get conversationId => $_getSZ(0);
  @$pb.TagNumber(1)
  set conversationId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasConversationId() => $_has(0);
  @$pb.TagNumber(1)
  void clearConversationId() => $_clearField(1);
}

/// ---- conversation/create_private ----
/// 创建或恢复到好友的私聊会话
class CreatePrivateConversationReq extends $pb.GeneratedMessage {
  factory CreatePrivateConversationReq({
    $fixnum.Int64? uid,
  }) {
    final result = create();
    if (uid != null) result.uid = uid;
    return result;
  }

  CreatePrivateConversationReq._();

  factory CreatePrivateConversationReq.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory CreatePrivateConversationReq.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'CreatePrivateConversationReq',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.conversation'),
      createEmptyInstance: create)
    ..aInt64(1, _omitFieldNames ? '' : 'uid')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  CreatePrivateConversationReq clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  CreatePrivateConversationReq copyWith(
          void Function(CreatePrivateConversationReq) updates) =>
      super.copyWith(
              (message) => updates(message as CreatePrivateConversationReq))
          as CreatePrivateConversationReq;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static CreatePrivateConversationReq create() =>
      CreatePrivateConversationReq._();
  @$core.override
  CreatePrivateConversationReq createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static CreatePrivateConversationReq getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<CreatePrivateConversationReq>(create);
  static CreatePrivateConversationReq? _defaultInstance;

  @$pb.TagNumber(1)
  $fixnum.Int64 get uid => $_getI64(0);
  @$pb.TagNumber(1)
  set uid($fixnum.Int64 value) => $_setInt64(0, value);
  @$pb.TagNumber(1)
  $core.bool hasUid() => $_has(0);
  @$pb.TagNumber(1)
  void clearUid() => $_clearField(1);
}

class CreatePrivateConversationResp extends $pb.GeneratedMessage {
  factory CreatePrivateConversationResp({
    $core.String? conversationId,
  }) {
    final result = create();
    if (conversationId != null) result.conversationId = conversationId;
    return result;
  }

  CreatePrivateConversationResp._();

  factory CreatePrivateConversationResp.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory CreatePrivateConversationResp.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'CreatePrivateConversationResp',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.conversation'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'conversationId')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  CreatePrivateConversationResp clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  CreatePrivateConversationResp copyWith(
          void Function(CreatePrivateConversationResp) updates) =>
      super.copyWith(
              (message) => updates(message as CreatePrivateConversationResp))
          as CreatePrivateConversationResp;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static CreatePrivateConversationResp create() =>
      CreatePrivateConversationResp._();
  @$core.override
  CreatePrivateConversationResp createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static CreatePrivateConversationResp getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<CreatePrivateConversationResp>(create);
  static CreatePrivateConversationResp? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get conversationId => $_getSZ(0);
  @$pb.TagNumber(1)
  set conversationId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasConversationId() => $_has(0);
  @$pb.TagNumber(1)
  void clearConversationId() => $_clearField(1);
}

const $core.bool _omitFieldNames =
    $core.bool.fromEnvironment('protobuf.omit_field_names');
const $core.bool _omitMessageNames =
    $core.bool.fromEnvironment('protobuf.omit_message_names');
