// This is a generated file - do not edit.
//
// Generated from nebula/friend/friend.proto.

// @dart = 3.3

// ignore_for_file: annotate_overrides, camel_case_types, comment_references
// ignore_for_file: constant_identifier_names
// ignore_for_file: curly_braces_in_flow_control_structures
// ignore_for_file: deprecated_member_use_from_same_package, library_prefixes
// ignore_for_file: non_constant_identifier_names, prefer_relative_imports

import 'dart:core' as $core;

import 'package:fixnum/fixnum.dart' as $fixnum;
import 'package:protobuf/protobuf.dart' as $pb;

import 'friend.pbenum.dart';

export 'package:protobuf/protobuf.dart' show GeneratedMessageGenericExtensions;

export 'friend.pbenum.dart';

/// ---- friend/add ----
/// 发送好友申请
class FriendAddReq extends $pb.GeneratedMessage {
  factory FriendAddReq({
    $fixnum.Int64? toUid,
    $core.String? message,
  }) {
    final result = create();
    if (toUid != null) result.toUid = toUid;
    if (message != null) result.message = message;
    return result;
  }

  FriendAddReq._();

  factory FriendAddReq.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory FriendAddReq.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'FriendAddReq',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.friend'),
      createEmptyInstance: create)
    ..aInt64(1, _omitFieldNames ? '' : 'toUid')
    ..aOS(2, _omitFieldNames ? '' : 'message')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  FriendAddReq clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  FriendAddReq copyWith(void Function(FriendAddReq) updates) =>
      super.copyWith((message) => updates(message as FriendAddReq))
          as FriendAddReq;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static FriendAddReq create() => FriendAddReq._();
  @$core.override
  FriendAddReq createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static FriendAddReq getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<FriendAddReq>(create);
  static FriendAddReq? _defaultInstance;

  @$pb.TagNumber(1)
  $fixnum.Int64 get toUid => $_getI64(0);
  @$pb.TagNumber(1)
  set toUid($fixnum.Int64 value) => $_setInt64(0, value);
  @$pb.TagNumber(1)
  $core.bool hasToUid() => $_has(0);
  @$pb.TagNumber(1)
  void clearToUid() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get message => $_getSZ(1);
  @$pb.TagNumber(2)
  set message($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasMessage() => $_has(1);
  @$pb.TagNumber(2)
  void clearMessage() => $_clearField(2);
}

/// 好友申请响应
class FriendAddResp extends $pb.GeneratedMessage {
  factory FriendAddResp({
    $fixnum.Int64? requestId,
  }) {
    final result = create();
    if (requestId != null) result.requestId = requestId;
    return result;
  }

  FriendAddResp._();

  factory FriendAddResp.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory FriendAddResp.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'FriendAddResp',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.friend'),
      createEmptyInstance: create)
    ..aInt64(1, _omitFieldNames ? '' : 'requestId')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  FriendAddResp clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  FriendAddResp copyWith(void Function(FriendAddResp) updates) =>
      super.copyWith((message) => updates(message as FriendAddResp))
          as FriendAddResp;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static FriendAddResp create() => FriendAddResp._();
  @$core.override
  FriendAddResp createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static FriendAddResp getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<FriendAddResp>(create);
  static FriendAddResp? _defaultInstance;

  @$pb.TagNumber(1)
  $fixnum.Int64 get requestId => $_getI64(0);
  @$pb.TagNumber(1)
  set requestId($fixnum.Int64 value) => $_setInt64(0, value);
  @$pb.TagNumber(1)
  $core.bool hasRequestId() => $_has(0);
  @$pb.TagNumber(1)
  void clearRequestId() => $_clearField(1);
}

/// ---- friend/accept ----
/// 同意好友申请
/// 此接口响应不包含业务数据（无 result 字段），仅通过 Response.code 和 Response.msg 表示操作结果
class FriendAcceptReq extends $pb.GeneratedMessage {
  factory FriendAcceptReq({
    $fixnum.Int64? requestId,
  }) {
    final result = create();
    if (requestId != null) result.requestId = requestId;
    return result;
  }

  FriendAcceptReq._();

  factory FriendAcceptReq.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory FriendAcceptReq.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'FriendAcceptReq',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.friend'),
      createEmptyInstance: create)
    ..aInt64(1, _omitFieldNames ? '' : 'requestId')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  FriendAcceptReq clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  FriendAcceptReq copyWith(void Function(FriendAcceptReq) updates) =>
      super.copyWith((message) => updates(message as FriendAcceptReq))
          as FriendAcceptReq;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static FriendAcceptReq create() => FriendAcceptReq._();
  @$core.override
  FriendAcceptReq createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static FriendAcceptReq getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<FriendAcceptReq>(create);
  static FriendAcceptReq? _defaultInstance;

  @$pb.TagNumber(1)
  $fixnum.Int64 get requestId => $_getI64(0);
  @$pb.TagNumber(1)
  set requestId($fixnum.Int64 value) => $_setInt64(0, value);
  @$pb.TagNumber(1)
  $core.bool hasRequestId() => $_has(0);
  @$pb.TagNumber(1)
  void clearRequestId() => $_clearField(1);
}

/// ---- friend/reject ----
/// 拒绝好友申请
/// 此接口响应不包含业务数据（无 result 字段），仅通过 Response.code 和 Response.msg 表示操作结果
class FriendRejectReq extends $pb.GeneratedMessage {
  factory FriendRejectReq({
    $fixnum.Int64? requestId,
  }) {
    final result = create();
    if (requestId != null) result.requestId = requestId;
    return result;
  }

  FriendRejectReq._();

  factory FriendRejectReq.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory FriendRejectReq.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'FriendRejectReq',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.friend'),
      createEmptyInstance: create)
    ..aInt64(1, _omitFieldNames ? '' : 'requestId')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  FriendRejectReq clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  FriendRejectReq copyWith(void Function(FriendRejectReq) updates) =>
      super.copyWith((message) => updates(message as FriendRejectReq))
          as FriendRejectReq;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static FriendRejectReq create() => FriendRejectReq._();
  @$core.override
  FriendRejectReq createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static FriendRejectReq getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<FriendRejectReq>(create);
  static FriendRejectReq? _defaultInstance;

  @$pb.TagNumber(1)
  $fixnum.Int64 get requestId => $_getI64(0);
  @$pb.TagNumber(1)
  set requestId($fixnum.Int64 value) => $_setInt64(0, value);
  @$pb.TagNumber(1)
  $core.bool hasRequestId() => $_has(0);
  @$pb.TagNumber(1)
  void clearRequestId() => $_clearField(1);
}

/// ---- friend/delete ----
/// 删除好友
/// 此接口响应不包含业务数据（无 result 字段），仅通过 Response.code 和 Response.msg 表示操作结果
class FriendDeleteReq extends $pb.GeneratedMessage {
  factory FriendDeleteReq({
    $fixnum.Int64? uid,
  }) {
    final result = create();
    if (uid != null) result.uid = uid;
    return result;
  }

  FriendDeleteReq._();

  factory FriendDeleteReq.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory FriendDeleteReq.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'FriendDeleteReq',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.friend'),
      createEmptyInstance: create)
    ..aInt64(1, _omitFieldNames ? '' : 'uid')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  FriendDeleteReq clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  FriendDeleteReq copyWith(void Function(FriendDeleteReq) updates) =>
      super.copyWith((message) => updates(message as FriendDeleteReq))
          as FriendDeleteReq;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static FriendDeleteReq create() => FriendDeleteReq._();
  @$core.override
  FriendDeleteReq createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static FriendDeleteReq getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<FriendDeleteReq>(create);
  static FriendDeleteReq? _defaultInstance;

  @$pb.TagNumber(1)
  $fixnum.Int64 get uid => $_getI64(0);
  @$pb.TagNumber(1)
  set uid($fixnum.Int64 value) => $_setInt64(0, value);
  @$pb.TagNumber(1)
  $core.bool hasUid() => $_has(0);
  @$pb.TagNumber(1)
  void clearUid() => $_clearField(1);
}

/// ---- friend/list ----
/// 获取好友列表，支持游标分页（D-46）
class FriendListReq extends $pb.GeneratedMessage {
  factory FriendListReq({
    $fixnum.Int64? cursor,
    $core.int? limit,
  }) {
    final result = create();
    if (cursor != null) result.cursor = cursor;
    if (limit != null) result.limit = limit;
    return result;
  }

  FriendListReq._();

  factory FriendListReq.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory FriendListReq.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'FriendListReq',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.friend'),
      createEmptyInstance: create)
    ..aInt64(1, _omitFieldNames ? '' : 'cursor')
    ..aI(2, _omitFieldNames ? '' : 'limit')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  FriendListReq clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  FriendListReq copyWith(void Function(FriendListReq) updates) =>
      super.copyWith((message) => updates(message as FriendListReq))
          as FriendListReq;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static FriendListReq create() => FriendListReq._();
  @$core.override
  FriendListReq createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static FriendListReq getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<FriendListReq>(create);
  static FriendListReq? _defaultInstance;

  @$pb.TagNumber(1)
  $fixnum.Int64 get cursor => $_getI64(0);
  @$pb.TagNumber(1)
  set cursor($fixnum.Int64 value) => $_setInt64(0, value);
  @$pb.TagNumber(1)
  $core.bool hasCursor() => $_has(0);
  @$pb.TagNumber(1)
  void clearCursor() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.int get limit => $_getIZ(1);
  @$pb.TagNumber(2)
  set limit($core.int value) => $_setSignedInt32(1, value);
  @$pb.TagNumber(2)
  $core.bool hasLimit() => $_has(1);
  @$pb.TagNumber(2)
  void clearLimit() => $_clearField(2);
}

/// 好友列表响应
class FriendListResp extends $pb.GeneratedMessage {
  factory FriendListResp({
    $core.Iterable<FriendBrief>? friends,
    $fixnum.Int64? nextCursor,
    $core.bool? hasMore,
  }) {
    final result = create();
    if (friends != null) result.friends.addAll(friends);
    if (nextCursor != null) result.nextCursor = nextCursor;
    if (hasMore != null) result.hasMore = hasMore;
    return result;
  }

  FriendListResp._();

  factory FriendListResp.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory FriendListResp.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'FriendListResp',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.friend'),
      createEmptyInstance: create)
    ..pPM<FriendBrief>(1, _omitFieldNames ? '' : 'friends',
        subBuilder: FriendBrief.create)
    ..aInt64(2, _omitFieldNames ? '' : 'nextCursor')
    ..aOB(3, _omitFieldNames ? '' : 'hasMore')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  FriendListResp clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  FriendListResp copyWith(void Function(FriendListResp) updates) =>
      super.copyWith((message) => updates(message as FriendListResp))
          as FriendListResp;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static FriendListResp create() => FriendListResp._();
  @$core.override
  FriendListResp createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static FriendListResp getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<FriendListResp>(create);
  static FriendListResp? _defaultInstance;

  @$pb.TagNumber(1)
  $pb.PbList<FriendBrief> get friends => $_getList(0);

  @$pb.TagNumber(2)
  $fixnum.Int64 get nextCursor => $_getI64(1);
  @$pb.TagNumber(2)
  set nextCursor($fixnum.Int64 value) => $_setInt64(1, value);
  @$pb.TagNumber(2)
  $core.bool hasNextCursor() => $_has(1);
  @$pb.TagNumber(2)
  void clearNextCursor() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.bool get hasMore => $_getBF(2);
  @$pb.TagNumber(3)
  set hasMore($core.bool value) => $_setBool(2, value);
  @$pb.TagNumber(3)
  $core.bool hasHasMore() => $_has(2);
  @$pb.TagNumber(3)
  void clearHasMore() => $_clearField(3);
}

/// 好友简要信息
class FriendBrief extends $pb.GeneratedMessage {
  factory FriendBrief({
    $fixnum.Int64? uid,
    $core.String? username,
    $core.String? displayName,
    $core.String? avatarUrl,
    $core.int? status,
    $fixnum.Int64? createdAt,
  }) {
    final result = create();
    if (uid != null) result.uid = uid;
    if (username != null) result.username = username;
    if (displayName != null) result.displayName = displayName;
    if (avatarUrl != null) result.avatarUrl = avatarUrl;
    if (status != null) result.status = status;
    if (createdAt != null) result.createdAt = createdAt;
    return result;
  }

  FriendBrief._();

  factory FriendBrief.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory FriendBrief.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'FriendBrief',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.friend'),
      createEmptyInstance: create)
    ..aInt64(1, _omitFieldNames ? '' : 'uid')
    ..aOS(2, _omitFieldNames ? '' : 'username')
    ..aOS(3, _omitFieldNames ? '' : 'displayName')
    ..aOS(4, _omitFieldNames ? '' : 'avatarUrl')
    ..aI(5, _omitFieldNames ? '' : 'status')
    ..aInt64(6, _omitFieldNames ? '' : 'createdAt')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  FriendBrief clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  FriendBrief copyWith(void Function(FriendBrief) updates) =>
      super.copyWith((message) => updates(message as FriendBrief))
          as FriendBrief;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static FriendBrief create() => FriendBrief._();
  @$core.override
  FriendBrief createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static FriendBrief getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<FriendBrief>(create);
  static FriendBrief? _defaultInstance;

  @$pb.TagNumber(1)
  $fixnum.Int64 get uid => $_getI64(0);
  @$pb.TagNumber(1)
  set uid($fixnum.Int64 value) => $_setInt64(0, value);
  @$pb.TagNumber(1)
  $core.bool hasUid() => $_has(0);
  @$pb.TagNumber(1)
  void clearUid() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get username => $_getSZ(1);
  @$pb.TagNumber(2)
  set username($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasUsername() => $_has(1);
  @$pb.TagNumber(2)
  void clearUsername() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get displayName => $_getSZ(2);
  @$pb.TagNumber(3)
  set displayName($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasDisplayName() => $_has(2);
  @$pb.TagNumber(3)
  void clearDisplayName() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.String get avatarUrl => $_getSZ(3);
  @$pb.TagNumber(4)
  set avatarUrl($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasAvatarUrl() => $_has(3);
  @$pb.TagNumber(4)
  void clearAvatarUrl() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.int get status => $_getIZ(4);
  @$pb.TagNumber(5)
  set status($core.int value) => $_setSignedInt32(4, value);
  @$pb.TagNumber(5)
  $core.bool hasStatus() => $_has(4);
  @$pb.TagNumber(5)
  void clearStatus() => $_clearField(5);

  @$pb.TagNumber(6)
  $fixnum.Int64 get createdAt => $_getI64(5);
  @$pb.TagNumber(6)
  set createdAt($fixnum.Int64 value) => $_setInt64(5, value);
  @$pb.TagNumber(6)
  $core.bool hasCreatedAt() => $_has(5);
  @$pb.TagNumber(6)
  void clearCreatedAt() => $_clearField(6);
}

class FriendRequestsReq extends $pb.GeneratedMessage {
  factory FriendRequestsReq({
    FriendRequestDirection? direction,
  }) {
    final result = create();
    if (direction != null) result.direction = direction;
    return result;
  }

  FriendRequestsReq._();

  factory FriendRequestsReq.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory FriendRequestsReq.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'FriendRequestsReq',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.friend'),
      createEmptyInstance: create)
    ..aE<FriendRequestDirection>(1, _omitFieldNames ? '' : 'direction',
        enumValues: FriendRequestDirection.values)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  FriendRequestsReq clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  FriendRequestsReq copyWith(void Function(FriendRequestsReq) updates) =>
      super.copyWith((message) => updates(message as FriendRequestsReq))
          as FriendRequestsReq;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static FriendRequestsReq create() => FriendRequestsReq._();
  @$core.override
  FriendRequestsReq createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static FriendRequestsReq getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<FriendRequestsReq>(create);
  static FriendRequestsReq? _defaultInstance;

  @$pb.TagNumber(1)
  FriendRequestDirection get direction => $_getN(0);
  @$pb.TagNumber(1)
  set direction(FriendRequestDirection value) => $_setField(1, value);
  @$pb.TagNumber(1)
  $core.bool hasDirection() => $_has(0);
  @$pb.TagNumber(1)
  void clearDirection() => $_clearField(1);
}

/// 好友申请列表响应
class FriendRequestsResp extends $pb.GeneratedMessage {
  factory FriendRequestsResp({
    $core.Iterable<FriendRequestItem>? requests,
  }) {
    final result = create();
    if (requests != null) result.requests.addAll(requests);
    return result;
  }

  FriendRequestsResp._();

  factory FriendRequestsResp.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory FriendRequestsResp.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'FriendRequestsResp',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.friend'),
      createEmptyInstance: create)
    ..pPM<FriendRequestItem>(1, _omitFieldNames ? '' : 'requests',
        subBuilder: FriendRequestItem.create)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  FriendRequestsResp clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  FriendRequestsResp copyWith(void Function(FriendRequestsResp) updates) =>
      super.copyWith((message) => updates(message as FriendRequestsResp))
          as FriendRequestsResp;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static FriendRequestsResp create() => FriendRequestsResp._();
  @$core.override
  FriendRequestsResp createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static FriendRequestsResp getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<FriendRequestsResp>(create);
  static FriendRequestsResp? _defaultInstance;

  @$pb.TagNumber(1)
  $pb.PbList<FriendRequestItem> get requests => $_getList(0);
}

/// 好友申请条目
class FriendRequestItem extends $pb.GeneratedMessage {
  factory FriendRequestItem({
    $fixnum.Int64? requestId,
    $fixnum.Int64? fromUid,
    $core.String? fromUsername,
    $core.String? fromAvatar,
    $core.String? message,
    FriendRequestStatus? status,
    $fixnum.Int64? createdAt,
    FriendRequestDirection? direction,
  }) {
    final result = create();
    if (requestId != null) result.requestId = requestId;
    if (fromUid != null) result.fromUid = fromUid;
    if (fromUsername != null) result.fromUsername = fromUsername;
    if (fromAvatar != null) result.fromAvatar = fromAvatar;
    if (message != null) result.message = message;
    if (status != null) result.status = status;
    if (createdAt != null) result.createdAt = createdAt;
    if (direction != null) result.direction = direction;
    return result;
  }

  FriendRequestItem._();

  factory FriendRequestItem.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory FriendRequestItem.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'FriendRequestItem',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.friend'),
      createEmptyInstance: create)
    ..aInt64(1, _omitFieldNames ? '' : 'requestId')
    ..aInt64(2, _omitFieldNames ? '' : 'fromUid')
    ..aOS(3, _omitFieldNames ? '' : 'fromUsername')
    ..aOS(4, _omitFieldNames ? '' : 'fromAvatar')
    ..aOS(5, _omitFieldNames ? '' : 'message')
    ..aE<FriendRequestStatus>(6, _omitFieldNames ? '' : 'status',
        enumValues: FriendRequestStatus.values)
    ..aInt64(7, _omitFieldNames ? '' : 'createdAt')
    ..aE<FriendRequestDirection>(8, _omitFieldNames ? '' : 'direction',
        enumValues: FriendRequestDirection.values)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  FriendRequestItem clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  FriendRequestItem copyWith(void Function(FriendRequestItem) updates) =>
      super.copyWith((message) => updates(message as FriendRequestItem))
          as FriendRequestItem;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static FriendRequestItem create() => FriendRequestItem._();
  @$core.override
  FriendRequestItem createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static FriendRequestItem getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<FriendRequestItem>(create);
  static FriendRequestItem? _defaultInstance;

  @$pb.TagNumber(1)
  $fixnum.Int64 get requestId => $_getI64(0);
  @$pb.TagNumber(1)
  set requestId($fixnum.Int64 value) => $_setInt64(0, value);
  @$pb.TagNumber(1)
  $core.bool hasRequestId() => $_has(0);
  @$pb.TagNumber(1)
  void clearRequestId() => $_clearField(1);

  @$pb.TagNumber(2)
  $fixnum.Int64 get fromUid => $_getI64(1);
  @$pb.TagNumber(2)
  set fromUid($fixnum.Int64 value) => $_setInt64(1, value);
  @$pb.TagNumber(2)
  $core.bool hasFromUid() => $_has(1);
  @$pb.TagNumber(2)
  void clearFromUid() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get fromUsername => $_getSZ(2);
  @$pb.TagNumber(3)
  set fromUsername($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasFromUsername() => $_has(2);
  @$pb.TagNumber(3)
  void clearFromUsername() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.String get fromAvatar => $_getSZ(3);
  @$pb.TagNumber(4)
  set fromAvatar($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasFromAvatar() => $_has(3);
  @$pb.TagNumber(4)
  void clearFromAvatar() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.String get message => $_getSZ(4);
  @$pb.TagNumber(5)
  set message($core.String value) => $_setString(4, value);
  @$pb.TagNumber(5)
  $core.bool hasMessage() => $_has(4);
  @$pb.TagNumber(5)
  void clearMessage() => $_clearField(5);

  @$pb.TagNumber(6)
  FriendRequestStatus get status => $_getN(5);
  @$pb.TagNumber(6)
  set status(FriendRequestStatus value) => $_setField(6, value);
  @$pb.TagNumber(6)
  $core.bool hasStatus() => $_has(5);
  @$pb.TagNumber(6)
  void clearStatus() => $_clearField(6);

  @$pb.TagNumber(7)
  $fixnum.Int64 get createdAt => $_getI64(6);
  @$pb.TagNumber(7)
  set createdAt($fixnum.Int64 value) => $_setInt64(6, value);
  @$pb.TagNumber(7)
  $core.bool hasCreatedAt() => $_has(6);
  @$pb.TagNumber(7)
  void clearCreatedAt() => $_clearField(7);

  @$pb.TagNumber(8)
  FriendRequestDirection get direction => $_getN(7);
  @$pb.TagNumber(8)
  set direction(FriendRequestDirection value) => $_setField(8, value);
  @$pb.TagNumber(8)
  $core.bool hasDirection() => $_has(7);
  @$pb.TagNumber(8)
  void clearDirection() => $_clearField(8);
}

/// 好友申请推送载荷（pushEventType = FRIEND_REQUEST）
class FriendRequestPayload extends $pb.GeneratedMessage {
  factory FriendRequestPayload({
    $fixnum.Int64? requestId,
    $fixnum.Int64? fromUid,
    $core.String? fromUsername,
    $core.String? fromAvatar,
    $core.String? message,
  }) {
    final result = create();
    if (requestId != null) result.requestId = requestId;
    if (fromUid != null) result.fromUid = fromUid;
    if (fromUsername != null) result.fromUsername = fromUsername;
    if (fromAvatar != null) result.fromAvatar = fromAvatar;
    if (message != null) result.message = message;
    return result;
  }

  FriendRequestPayload._();

  factory FriendRequestPayload.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory FriendRequestPayload.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'FriendRequestPayload',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.friend'),
      createEmptyInstance: create)
    ..aInt64(1, _omitFieldNames ? '' : 'requestId')
    ..aInt64(2, _omitFieldNames ? '' : 'fromUid')
    ..aOS(3, _omitFieldNames ? '' : 'fromUsername')
    ..aOS(4, _omitFieldNames ? '' : 'fromAvatar')
    ..aOS(5, _omitFieldNames ? '' : 'message')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  FriendRequestPayload clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  FriendRequestPayload copyWith(void Function(FriendRequestPayload) updates) =>
      super.copyWith((message) => updates(message as FriendRequestPayload))
          as FriendRequestPayload;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static FriendRequestPayload create() => FriendRequestPayload._();
  @$core.override
  FriendRequestPayload createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static FriendRequestPayload getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<FriendRequestPayload>(create);
  static FriendRequestPayload? _defaultInstance;

  @$pb.TagNumber(1)
  $fixnum.Int64 get requestId => $_getI64(0);
  @$pb.TagNumber(1)
  set requestId($fixnum.Int64 value) => $_setInt64(0, value);
  @$pb.TagNumber(1)
  $core.bool hasRequestId() => $_has(0);
  @$pb.TagNumber(1)
  void clearRequestId() => $_clearField(1);

  @$pb.TagNumber(2)
  $fixnum.Int64 get fromUid => $_getI64(1);
  @$pb.TagNumber(2)
  set fromUid($fixnum.Int64 value) => $_setInt64(1, value);
  @$pb.TagNumber(2)
  $core.bool hasFromUid() => $_has(1);
  @$pb.TagNumber(2)
  void clearFromUid() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get fromUsername => $_getSZ(2);
  @$pb.TagNumber(3)
  set fromUsername($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasFromUsername() => $_has(2);
  @$pb.TagNumber(3)
  void clearFromUsername() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.String get fromAvatar => $_getSZ(3);
  @$pb.TagNumber(4)
  set fromAvatar($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasFromAvatar() => $_has(3);
  @$pb.TagNumber(4)
  void clearFromAvatar() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.String get message => $_getSZ(4);
  @$pb.TagNumber(5)
  set message($core.String value) => $_setString(4, value);
  @$pb.TagNumber(5)
  $core.bool hasMessage() => $_has(4);
  @$pb.TagNumber(5)
  void clearMessage() => $_clearField(5);
}

/// 好友接受推送载荷（pushEventType = FRIEND_ACCEPTED）
class FriendAcceptedPayload extends $pb.GeneratedMessage {
  factory FriendAcceptedPayload({
    $fixnum.Int64? uid,
    $core.String? conversationId,
  }) {
    final result = create();
    if (uid != null) result.uid = uid;
    if (conversationId != null) result.conversationId = conversationId;
    return result;
  }

  FriendAcceptedPayload._();

  factory FriendAcceptedPayload.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory FriendAcceptedPayload.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'FriendAcceptedPayload',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.friend'),
      createEmptyInstance: create)
    ..aInt64(1, _omitFieldNames ? '' : 'uid')
    ..aOS(2, _omitFieldNames ? '' : 'conversationId')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  FriendAcceptedPayload clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  FriendAcceptedPayload copyWith(
          void Function(FriendAcceptedPayload) updates) =>
      super.copyWith((message) => updates(message as FriendAcceptedPayload))
          as FriendAcceptedPayload;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static FriendAcceptedPayload create() => FriendAcceptedPayload._();
  @$core.override
  FriendAcceptedPayload createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static FriendAcceptedPayload getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<FriendAcceptedPayload>(create);
  static FriendAcceptedPayload? _defaultInstance;

  @$pb.TagNumber(1)
  $fixnum.Int64 get uid => $_getI64(0);
  @$pb.TagNumber(1)
  set uid($fixnum.Int64 value) => $_setInt64(0, value);
  @$pb.TagNumber(1)
  $core.bool hasUid() => $_has(0);
  @$pb.TagNumber(1)
  void clearUid() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get conversationId => $_getSZ(1);
  @$pb.TagNumber(2)
  set conversationId($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasConversationId() => $_has(1);
  @$pb.TagNumber(2)
  void clearConversationId() => $_clearField(2);
}

/// 在线状态变更推送载荷（pushEventType = STATUS_CHANGED）
class StatusChangedPayload extends $pb.GeneratedMessage {
  factory StatusChangedPayload({
    $fixnum.Int64? uid,
    $core.int? status,
  }) {
    final result = create();
    if (uid != null) result.uid = uid;
    if (status != null) result.status = status;
    return result;
  }

  StatusChangedPayload._();

  factory StatusChangedPayload.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory StatusChangedPayload.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'StatusChangedPayload',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.friend'),
      createEmptyInstance: create)
    ..aInt64(1, _omitFieldNames ? '' : 'uid')
    ..aI(2, _omitFieldNames ? '' : 'status')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  StatusChangedPayload clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  StatusChangedPayload copyWith(void Function(StatusChangedPayload) updates) =>
      super.copyWith((message) => updates(message as StatusChangedPayload))
          as StatusChangedPayload;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static StatusChangedPayload create() => StatusChangedPayload._();
  @$core.override
  StatusChangedPayload createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static StatusChangedPayload getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<StatusChangedPayload>(create);
  static StatusChangedPayload? _defaultInstance;

  @$pb.TagNumber(1)
  $fixnum.Int64 get uid => $_getI64(0);
  @$pb.TagNumber(1)
  set uid($fixnum.Int64 value) => $_setInt64(0, value);
  @$pb.TagNumber(1)
  $core.bool hasUid() => $_has(0);
  @$pb.TagNumber(1)
  void clearUid() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.int get status => $_getIZ(1);
  @$pb.TagNumber(2)
  set status($core.int value) => $_setSignedInt32(1, value);
  @$pb.TagNumber(2)
  $core.bool hasStatus() => $_has(1);
  @$pb.TagNumber(2)
  void clearStatus() => $_clearField(2);
}

class FriendCheckRelationReq extends $pb.GeneratedMessage {
  factory FriendCheckRelationReq({
    $fixnum.Int64? uid,
  }) {
    final result = create();
    if (uid != null) result.uid = uid;
    return result;
  }

  FriendCheckRelationReq._();

  factory FriendCheckRelationReq.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory FriendCheckRelationReq.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'FriendCheckRelationReq',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.friend'),
      createEmptyInstance: create)
    ..aInt64(1, _omitFieldNames ? '' : 'uid')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  FriendCheckRelationReq clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  FriendCheckRelationReq copyWith(
          void Function(FriendCheckRelationReq) updates) =>
      super.copyWith((message) => updates(message as FriendCheckRelationReq))
          as FriendCheckRelationReq;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static FriendCheckRelationReq create() => FriendCheckRelationReq._();
  @$core.override
  FriendCheckRelationReq createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static FriendCheckRelationReq getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<FriendCheckRelationReq>(create);
  static FriendCheckRelationReq? _defaultInstance;

  @$pb.TagNumber(1)
  $fixnum.Int64 get uid => $_getI64(0);
  @$pb.TagNumber(1)
  set uid($fixnum.Int64 value) => $_setInt64(0, value);
  @$pb.TagNumber(1)
  $core.bool hasUid() => $_has(0);
  @$pb.TagNumber(1)
  void clearUid() => $_clearField(1);
}

class FriendCheckRelationResp extends $pb.GeneratedMessage {
  factory FriendCheckRelationResp({
    FriendRelationStatus? status,
    $fixnum.Int64? requestId,
  }) {
    final result = create();
    if (status != null) result.status = status;
    if (requestId != null) result.requestId = requestId;
    return result;
  }

  FriendCheckRelationResp._();

  factory FriendCheckRelationResp.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory FriendCheckRelationResp.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'FriendCheckRelationResp',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.friend'),
      createEmptyInstance: create)
    ..aE<FriendRelationStatus>(1, _omitFieldNames ? '' : 'status',
        enumValues: FriendRelationStatus.values)
    ..aInt64(2, _omitFieldNames ? '' : 'requestId')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  FriendCheckRelationResp clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  FriendCheckRelationResp copyWith(
          void Function(FriendCheckRelationResp) updates) =>
      super.copyWith((message) => updates(message as FriendCheckRelationResp))
          as FriendCheckRelationResp;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static FriendCheckRelationResp create() => FriendCheckRelationResp._();
  @$core.override
  FriendCheckRelationResp createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static FriendCheckRelationResp getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<FriendCheckRelationResp>(create);
  static FriendCheckRelationResp? _defaultInstance;

  @$pb.TagNumber(1)
  FriendRelationStatus get status => $_getN(0);
  @$pb.TagNumber(1)
  set status(FriendRelationStatus value) => $_setField(1, value);
  @$pb.TagNumber(1)
  $core.bool hasStatus() => $_has(0);
  @$pb.TagNumber(1)
  void clearStatus() => $_clearField(1);

  @$pb.TagNumber(2)
  $fixnum.Int64 get requestId => $_getI64(1);
  @$pb.TagNumber(2)
  set requestId($fixnum.Int64 value) => $_setInt64(1, value);
  @$pb.TagNumber(2)
  $core.bool hasRequestId() => $_has(1);
  @$pb.TagNumber(2)
  void clearRequestId() => $_clearField(2);
}

class FriendBatchCheckRelationReq extends $pb.GeneratedMessage {
  factory FriendBatchCheckRelationReq({
    $core.Iterable<$fixnum.Int64>? uids,
  }) {
    final result = create();
    if (uids != null) result.uids.addAll(uids);
    return result;
  }

  FriendBatchCheckRelationReq._();

  factory FriendBatchCheckRelationReq.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory FriendBatchCheckRelationReq.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'FriendBatchCheckRelationReq',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.friend'),
      createEmptyInstance: create)
    ..p<$fixnum.Int64>(1, _omitFieldNames ? '' : 'uids', $pb.PbFieldType.K6)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  FriendBatchCheckRelationReq clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  FriendBatchCheckRelationReq copyWith(
          void Function(FriendBatchCheckRelationReq) updates) =>
      super.copyWith(
              (message) => updates(message as FriendBatchCheckRelationReq))
          as FriendBatchCheckRelationReq;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static FriendBatchCheckRelationReq create() =>
      FriendBatchCheckRelationReq._();
  @$core.override
  FriendBatchCheckRelationReq createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static FriendBatchCheckRelationReq getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<FriendBatchCheckRelationReq>(create);
  static FriendBatchCheckRelationReq? _defaultInstance;

  @$pb.TagNumber(1)
  $pb.PbList<$fixnum.Int64> get uids => $_getList(0);
}

class FriendBatchCheckRelationResp extends $pb.GeneratedMessage {
  factory FriendBatchCheckRelationResp({
    $core.Iterable<FriendRelationItem>? items,
  }) {
    final result = create();
    if (items != null) result.items.addAll(items);
    return result;
  }

  FriendBatchCheckRelationResp._();

  factory FriendBatchCheckRelationResp.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory FriendBatchCheckRelationResp.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'FriendBatchCheckRelationResp',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.friend'),
      createEmptyInstance: create)
    ..pPM<FriendRelationItem>(1, _omitFieldNames ? '' : 'items',
        subBuilder: FriendRelationItem.create)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  FriendBatchCheckRelationResp clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  FriendBatchCheckRelationResp copyWith(
          void Function(FriendBatchCheckRelationResp) updates) =>
      super.copyWith(
              (message) => updates(message as FriendBatchCheckRelationResp))
          as FriendBatchCheckRelationResp;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static FriendBatchCheckRelationResp create() =>
      FriendBatchCheckRelationResp._();
  @$core.override
  FriendBatchCheckRelationResp createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static FriendBatchCheckRelationResp getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<FriendBatchCheckRelationResp>(create);
  static FriendBatchCheckRelationResp? _defaultInstance;

  @$pb.TagNumber(1)
  $pb.PbList<FriendRelationItem> get items => $_getList(0);
}

class FriendRelationItem extends $pb.GeneratedMessage {
  factory FriendRelationItem({
    $fixnum.Int64? uid,
    FriendRelationStatus? status,
    $fixnum.Int64? requestId,
  }) {
    final result = create();
    if (uid != null) result.uid = uid;
    if (status != null) result.status = status;
    if (requestId != null) result.requestId = requestId;
    return result;
  }

  FriendRelationItem._();

  factory FriendRelationItem.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory FriendRelationItem.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'FriendRelationItem',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.friend'),
      createEmptyInstance: create)
    ..aInt64(1, _omitFieldNames ? '' : 'uid')
    ..aE<FriendRelationStatus>(2, _omitFieldNames ? '' : 'status',
        enumValues: FriendRelationStatus.values)
    ..aInt64(3, _omitFieldNames ? '' : 'requestId')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  FriendRelationItem clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  FriendRelationItem copyWith(void Function(FriendRelationItem) updates) =>
      super.copyWith((message) => updates(message as FriendRelationItem))
          as FriendRelationItem;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static FriendRelationItem create() => FriendRelationItem._();
  @$core.override
  FriendRelationItem createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static FriendRelationItem getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<FriendRelationItem>(create);
  static FriendRelationItem? _defaultInstance;

  @$pb.TagNumber(1)
  $fixnum.Int64 get uid => $_getI64(0);
  @$pb.TagNumber(1)
  set uid($fixnum.Int64 value) => $_setInt64(0, value);
  @$pb.TagNumber(1)
  $core.bool hasUid() => $_has(0);
  @$pb.TagNumber(1)
  void clearUid() => $_clearField(1);

  @$pb.TagNumber(2)
  FriendRelationStatus get status => $_getN(1);
  @$pb.TagNumber(2)
  set status(FriendRelationStatus value) => $_setField(2, value);
  @$pb.TagNumber(2)
  $core.bool hasStatus() => $_has(1);
  @$pb.TagNumber(2)
  void clearStatus() => $_clearField(2);

  @$pb.TagNumber(3)
  $fixnum.Int64 get requestId => $_getI64(2);
  @$pb.TagNumber(3)
  set requestId($fixnum.Int64 value) => $_setInt64(2, value);
  @$pb.TagNumber(3)
  $core.bool hasRequestId() => $_has(2);
  @$pb.TagNumber(3)
  void clearRequestId() => $_clearField(3);
}

const $core.bool _omitFieldNames =
    $core.bool.fromEnvironment('protobuf.omit_field_names');
const $core.bool _omitMessageNames =
    $core.bool.fromEnvironment('protobuf.omit_message_names');
