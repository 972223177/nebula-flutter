// This is a generated file - do not edit.
//
// Generated from nebula/user/user.proto.

// @dart = 3.3

// ignore_for_file: annotate_overrides, camel_case_types, comment_references
// ignore_for_file: constant_identifier_names
// ignore_for_file: curly_braces_in_flow_control_structures
// ignore_for_file: deprecated_member_use_from_same_package, library_prefixes
// ignore_for_file: non_constant_identifier_names, prefer_relative_imports

import 'dart:core' as $core;

import 'package:fixnum/fixnum.dart' as $fixnum;
import 'package:protobuf/protobuf.dart' as $pb;

import '../common/common.pbenum.dart' as $0;
import 'user.pbenum.dart';

export 'package:protobuf/protobuf.dart' show GeneratedMessageGenericExtensions;

export 'user.pbenum.dart';

/// ---- user/login ----
/// 登录请求：支持用户名+密码登录或 token 登录
class LoginReq extends $pb.GeneratedMessage {
  factory LoginReq({
    $core.String? username,
    $core.String? password,
    $core.String? token,
    $0.DeviceType? deviceType,
    $fixnum.Int64? lastReceivedGlobalId,
    $core.String? deviceId,
  }) {
    final result = create();
    if (username != null) result.username = username;
    if (password != null) result.password = password;
    if (token != null) result.token = token;
    if (deviceType != null) result.deviceType = deviceType;
    if (lastReceivedGlobalId != null)
      result.lastReceivedGlobalId = lastReceivedGlobalId;
    if (deviceId != null) result.deviceId = deviceId;
    return result;
  }

  LoginReq._();

  factory LoginReq.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory LoginReq.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'LoginReq',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.user'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'username')
    ..aOS(2, _omitFieldNames ? '' : 'password')
    ..aOS(3, _omitFieldNames ? '' : 'token')
    ..aE<$0.DeviceType>(4, _omitFieldNames ? '' : 'deviceType',
        enumValues: $0.DeviceType.values)
    ..aInt64(5, _omitFieldNames ? '' : 'lastReceivedGlobalId')
    ..aOS(6, _omitFieldNames ? '' : 'deviceId')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  LoginReq clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  LoginReq copyWith(void Function(LoginReq) updates) =>
      super.copyWith((message) => updates(message as LoginReq)) as LoginReq;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static LoginReq create() => LoginReq._();
  @$core.override
  LoginReq createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static LoginReq getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<LoginReq>(create);
  static LoginReq? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get username => $_getSZ(0);
  @$pb.TagNumber(1)
  set username($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasUsername() => $_has(0);
  @$pb.TagNumber(1)
  void clearUsername() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get password => $_getSZ(1);
  @$pb.TagNumber(2)
  set password($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasPassword() => $_has(1);
  @$pb.TagNumber(2)
  void clearPassword() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get token => $_getSZ(2);
  @$pb.TagNumber(3)
  set token($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasToken() => $_has(2);
  @$pb.TagNumber(3)
  void clearToken() => $_clearField(3);

  @$pb.TagNumber(4)
  $0.DeviceType get deviceType => $_getN(3);
  @$pb.TagNumber(4)
  set deviceType($0.DeviceType value) => $_setField(4, value);
  @$pb.TagNumber(4)
  $core.bool hasDeviceType() => $_has(3);
  @$pb.TagNumber(4)
  void clearDeviceType() => $_clearField(4);

  @$pb.TagNumber(5)
  $fixnum.Int64 get lastReceivedGlobalId => $_getI64(4);
  @$pb.TagNumber(5)
  set lastReceivedGlobalId($fixnum.Int64 value) => $_setInt64(4, value);
  @$pb.TagNumber(5)
  $core.bool hasLastReceivedGlobalId() => $_has(4);
  @$pb.TagNumber(5)
  void clearLastReceivedGlobalId() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.String get deviceId => $_getSZ(5);
  @$pb.TagNumber(6)
  set deviceId($core.String value) => $_setString(5, value);
  @$pb.TagNumber(6)
  $core.bool hasDeviceId() => $_has(5);
  @$pb.TagNumber(6)
  void clearDeviceId() => $_clearField(6);
}

/// 登录响应
class LoginResp extends $pb.GeneratedMessage {
  factory LoginResp({
    $fixnum.Int64? userId,
    $fixnum.Int64? uid,
    $core.String? token,
    $fixnum.Int64? serverNow,
    $core.Iterable<$core.MapEntry<$core.String, $fixnum.Int64>>? lastReadInfo,
    $fixnum.Int64? serverLastMsgId,
    $0.DeviceType? deviceType,
    $core.String? deviceId,
    $core.String? toolsVersionHash,
    $core.String? skillsVersionHash,
  }) {
    final result = create();
    if (userId != null) result.userId = userId;
    if (uid != null) result.uid = uid;
    if (token != null) result.token = token;
    if (serverNow != null) result.serverNow = serverNow;
    if (lastReadInfo != null) result.lastReadInfo.addEntries(lastReadInfo);
    if (serverLastMsgId != null) result.serverLastMsgId = serverLastMsgId;
    if (deviceType != null) result.deviceType = deviceType;
    if (deviceId != null) result.deviceId = deviceId;
    if (toolsVersionHash != null) result.toolsVersionHash = toolsVersionHash;
    if (skillsVersionHash != null) result.skillsVersionHash = skillsVersionHash;
    return result;
  }

  LoginResp._();

  factory LoginResp.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory LoginResp.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'LoginResp',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.user'),
      createEmptyInstance: create)
    ..aInt64(1, _omitFieldNames ? '' : 'userId')
    ..aInt64(2, _omitFieldNames ? '' : 'uid')
    ..aOS(3, _omitFieldNames ? '' : 'token')
    ..aInt64(4, _omitFieldNames ? '' : 'serverNow')
    ..m<$core.String, $fixnum.Int64>(5, _omitFieldNames ? '' : 'lastReadInfo',
        entryClassName: 'LoginResp.LastReadInfoEntry',
        keyFieldType: $pb.PbFieldType.OS,
        valueFieldType: $pb.PbFieldType.O6,
        packageName: const $pb.PackageName('com.nebula.chat.user'))
    ..aInt64(6, _omitFieldNames ? '' : 'serverLastMsgId')
    ..aE<$0.DeviceType>(7, _omitFieldNames ? '' : 'deviceType',
        enumValues: $0.DeviceType.values)
    ..aOS(8, _omitFieldNames ? '' : 'deviceId')
    ..aOS(9, _omitFieldNames ? '' : 'toolsVersionHash')
    ..aOS(10, _omitFieldNames ? '' : 'skillsVersionHash')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  LoginResp clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  LoginResp copyWith(void Function(LoginResp) updates) =>
      super.copyWith((message) => updates(message as LoginResp)) as LoginResp;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static LoginResp create() => LoginResp._();
  @$core.override
  LoginResp createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static LoginResp getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<LoginResp>(create);
  static LoginResp? _defaultInstance;

  @$pb.TagNumber(1)
  $fixnum.Int64 get userId => $_getI64(0);
  @$pb.TagNumber(1)
  set userId($fixnum.Int64 value) => $_setInt64(0, value);
  @$pb.TagNumber(1)
  $core.bool hasUserId() => $_has(0);
  @$pb.TagNumber(1)
  void clearUserId() => $_clearField(1);

  @$pb.TagNumber(2)
  $fixnum.Int64 get uid => $_getI64(1);
  @$pb.TagNumber(2)
  set uid($fixnum.Int64 value) => $_setInt64(1, value);
  @$pb.TagNumber(2)
  $core.bool hasUid() => $_has(1);
  @$pb.TagNumber(2)
  void clearUid() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get token => $_getSZ(2);
  @$pb.TagNumber(3)
  set token($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasToken() => $_has(2);
  @$pb.TagNumber(3)
  void clearToken() => $_clearField(3);

  @$pb.TagNumber(4)
  $fixnum.Int64 get serverNow => $_getI64(3);
  @$pb.TagNumber(4)
  set serverNow($fixnum.Int64 value) => $_setInt64(3, value);
  @$pb.TagNumber(4)
  $core.bool hasServerNow() => $_has(3);
  @$pb.TagNumber(4)
  void clearServerNow() => $_clearField(4);

  @$pb.TagNumber(5)
  $pb.PbMap<$core.String, $fixnum.Int64> get lastReadInfo => $_getMap(4);

  @$pb.TagNumber(6)
  $fixnum.Int64 get serverLastMsgId => $_getI64(5);
  @$pb.TagNumber(6)
  set serverLastMsgId($fixnum.Int64 value) => $_setInt64(5, value);
  @$pb.TagNumber(6)
  $core.bool hasServerLastMsgId() => $_has(5);
  @$pb.TagNumber(6)
  void clearServerLastMsgId() => $_clearField(6);

  @$pb.TagNumber(7)
  $0.DeviceType get deviceType => $_getN(6);
  @$pb.TagNumber(7)
  set deviceType($0.DeviceType value) => $_setField(7, value);
  @$pb.TagNumber(7)
  $core.bool hasDeviceType() => $_has(6);
  @$pb.TagNumber(7)
  void clearDeviceType() => $_clearField(7);

  @$pb.TagNumber(8)
  $core.String get deviceId => $_getSZ(7);
  @$pb.TagNumber(8)
  set deviceId($core.String value) => $_setString(7, value);
  @$pb.TagNumber(8)
  $core.bool hasDeviceId() => $_has(7);
  @$pb.TagNumber(8)
  void clearDeviceId() => $_clearField(8);

  @$pb.TagNumber(9)
  $core.String get toolsVersionHash => $_getSZ(8);
  @$pb.TagNumber(9)
  set toolsVersionHash($core.String value) => $_setString(8, value);
  @$pb.TagNumber(9)
  $core.bool hasToolsVersionHash() => $_has(8);
  @$pb.TagNumber(9)
  void clearToolsVersionHash() => $_clearField(9);

  /// 会话内工具列表不会变化（静态装配），客户端重连/重新登录时刷新即可，无需每次推理拉取 tools/list
  @$pb.TagNumber(10)
  $core.String get skillsVersionHash => $_getSZ(9);
  @$pb.TagNumber(10)
  set skillsVersionHash($core.String value) => $_setString(9, value);
  @$pb.TagNumber(10)
  $core.bool hasSkillsVersionHash() => $_has(9);
  @$pb.TagNumber(10)
  void clearSkillsVersionHash() => $_clearField(10);
}

/// ---- user/register ----
/// 注册请求：创建新用户账户（D-01）
/// 注册成功后自动完成登录状态（注册即登录），无需客户端二次调用 login
class RegisterReq extends $pb.GeneratedMessage {
  factory RegisterReq({
    $core.String? username,
    $core.String? password,
    $core.String? nickname,
    $core.String? avatar,
    $0.DeviceType? deviceType,
    $core.String? deviceId,
  }) {
    final result = create();
    if (username != null) result.username = username;
    if (password != null) result.password = password;
    if (nickname != null) result.nickname = nickname;
    if (avatar != null) result.avatar = avatar;
    if (deviceType != null) result.deviceType = deviceType;
    if (deviceId != null) result.deviceId = deviceId;
    return result;
  }

  RegisterReq._();

  factory RegisterReq.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory RegisterReq.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'RegisterReq',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.user'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'username')
    ..aOS(2, _omitFieldNames ? '' : 'password')
    ..aOS(3, _omitFieldNames ? '' : 'nickname')
    ..aOS(4, _omitFieldNames ? '' : 'avatar')
    ..aE<$0.DeviceType>(5, _omitFieldNames ? '' : 'deviceType',
        enumValues: $0.DeviceType.values)
    ..aOS(6, _omitFieldNames ? '' : 'deviceId')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  RegisterReq clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  RegisterReq copyWith(void Function(RegisterReq) updates) =>
      super.copyWith((message) => updates(message as RegisterReq))
          as RegisterReq;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static RegisterReq create() => RegisterReq._();
  @$core.override
  RegisterReq createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static RegisterReq getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<RegisterReq>(create);
  static RegisterReq? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get username => $_getSZ(0);
  @$pb.TagNumber(1)
  set username($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasUsername() => $_has(0);
  @$pb.TagNumber(1)
  void clearUsername() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get password => $_getSZ(1);
  @$pb.TagNumber(2)
  set password($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasPassword() => $_has(1);
  @$pb.TagNumber(2)
  void clearPassword() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get nickname => $_getSZ(2);
  @$pb.TagNumber(3)
  set nickname($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasNickname() => $_has(2);
  @$pb.TagNumber(3)
  void clearNickname() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.String get avatar => $_getSZ(3);
  @$pb.TagNumber(4)
  set avatar($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasAvatar() => $_has(3);
  @$pb.TagNumber(4)
  void clearAvatar() => $_clearField(4);

  @$pb.TagNumber(5)
  $0.DeviceType get deviceType => $_getN(4);
  @$pb.TagNumber(5)
  set deviceType($0.DeviceType value) => $_setField(5, value);
  @$pb.TagNumber(5)
  $core.bool hasDeviceType() => $_has(4);
  @$pb.TagNumber(5)
  void clearDeviceType() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.String get deviceId => $_getSZ(5);
  @$pb.TagNumber(6)
  set deviceId($core.String value) => $_setString(5, value);
  @$pb.TagNumber(6)
  $core.bool hasDeviceId() => $_has(5);
  @$pb.TagNumber(6)
  void clearDeviceId() => $_clearField(6);
}

/// 注册响应
class RegisterResp extends $pb.GeneratedMessage {
  factory RegisterResp({
    $fixnum.Int64? uid,
    $core.String? token,
    $core.String? toolsVersionHash,
    $core.String? skillsVersionHash,
  }) {
    final result = create();
    if (uid != null) result.uid = uid;
    if (token != null) result.token = token;
    if (toolsVersionHash != null) result.toolsVersionHash = toolsVersionHash;
    if (skillsVersionHash != null) result.skillsVersionHash = skillsVersionHash;
    return result;
  }

  RegisterResp._();

  factory RegisterResp.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory RegisterResp.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'RegisterResp',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.user'),
      createEmptyInstance: create)
    ..aInt64(1, _omitFieldNames ? '' : 'uid')
    ..aOS(2, _omitFieldNames ? '' : 'token')
    ..aOS(3, _omitFieldNames ? '' : 'toolsVersionHash')
    ..aOS(4, _omitFieldNames ? '' : 'skillsVersionHash')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  RegisterResp clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  RegisterResp copyWith(void Function(RegisterResp) updates) =>
      super.copyWith((message) => updates(message as RegisterResp))
          as RegisterResp;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static RegisterResp create() => RegisterResp._();
  @$core.override
  RegisterResp createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static RegisterResp getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<RegisterResp>(create);
  static RegisterResp? _defaultInstance;

  @$pb.TagNumber(1)
  $fixnum.Int64 get uid => $_getI64(0);
  @$pb.TagNumber(1)
  set uid($fixnum.Int64 value) => $_setInt64(0, value);
  @$pb.TagNumber(1)
  $core.bool hasUid() => $_has(0);
  @$pb.TagNumber(1)
  void clearUid() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get token => $_getSZ(1);
  @$pb.TagNumber(2)
  set token($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasToken() => $_has(1);
  @$pb.TagNumber(2)
  void clearToken() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get toolsVersionHash => $_getSZ(2);
  @$pb.TagNumber(3)
  set toolsVersionHash($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasToolsVersionHash() => $_has(2);
  @$pb.TagNumber(3)
  void clearToolsVersionHash() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.String get skillsVersionHash => $_getSZ(3);
  @$pb.TagNumber(4)
  set skillsVersionHash($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasSkillsVersionHash() => $_has(3);
  @$pb.TagNumber(4)
  void clearSkillsVersionHash() => $_clearField(4);
}

/// ---- user/search ----
/// 搜索用户请求，根据关键词查找用户（游标分页）
class SearchUserReq extends $pb.GeneratedMessage {
  factory SearchUserReq({
    $core.String? keyword,
    $fixnum.Int64? cursor,
    $core.int? limit,
  }) {
    final result = create();
    if (keyword != null) result.keyword = keyword;
    if (cursor != null) result.cursor = cursor;
    if (limit != null) result.limit = limit;
    return result;
  }

  SearchUserReq._();

  factory SearchUserReq.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory SearchUserReq.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'SearchUserReq',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.user'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'keyword')
    ..aInt64(2, _omitFieldNames ? '' : 'cursor')
    ..aI(3, _omitFieldNames ? '' : 'limit')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  SearchUserReq clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  SearchUserReq copyWith(void Function(SearchUserReq) updates) =>
      super.copyWith((message) => updates(message as SearchUserReq))
          as SearchUserReq;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static SearchUserReq create() => SearchUserReq._();
  @$core.override
  SearchUserReq createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static SearchUserReq getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<SearchUserReq>(create);
  static SearchUserReq? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get keyword => $_getSZ(0);
  @$pb.TagNumber(1)
  set keyword($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasKeyword() => $_has(0);
  @$pb.TagNumber(1)
  void clearKeyword() => $_clearField(1);

  @$pb.TagNumber(2)
  $fixnum.Int64 get cursor => $_getI64(1);
  @$pb.TagNumber(2)
  set cursor($fixnum.Int64 value) => $_setInt64(1, value);
  @$pb.TagNumber(2)
  $core.bool hasCursor() => $_has(1);
  @$pb.TagNumber(2)
  void clearCursor() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.int get limit => $_getIZ(2);
  @$pb.TagNumber(3)
  set limit($core.int value) => $_setSignedInt32(2, value);
  @$pb.TagNumber(3)
  $core.bool hasLimit() => $_has(2);
  @$pb.TagNumber(3)
  void clearLimit() => $_clearField(3);
}

/// 搜索用户响应
class SearchUserResp extends $pb.GeneratedMessage {
  factory SearchUserResp({
    $core.Iterable<UserBrief>? users,
    $fixnum.Int64? nextCursor,
    $core.bool? hasMore,
  }) {
    final result = create();
    if (users != null) result.users.addAll(users);
    if (nextCursor != null) result.nextCursor = nextCursor;
    if (hasMore != null) result.hasMore = hasMore;
    return result;
  }

  SearchUserResp._();

  factory SearchUserResp.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory SearchUserResp.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'SearchUserResp',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.user'),
      createEmptyInstance: create)
    ..pPM<UserBrief>(1, _omitFieldNames ? '' : 'users',
        subBuilder: UserBrief.create)
    ..aInt64(2, _omitFieldNames ? '' : 'nextCursor')
    ..aOB(3, _omitFieldNames ? '' : 'hasMore')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  SearchUserResp clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  SearchUserResp copyWith(void Function(SearchUserResp) updates) =>
      super.copyWith((message) => updates(message as SearchUserResp))
          as SearchUserResp;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static SearchUserResp create() => SearchUserResp._();
  @$core.override
  SearchUserResp createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static SearchUserResp getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<SearchUserResp>(create);
  static SearchUserResp? _defaultInstance;

  @$pb.TagNumber(1)
  $pb.PbList<UserBrief> get users => $_getList(0);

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

/// ---- user/getProfile ----
/// 获取用户公开资料
class GetProfileReq extends $pb.GeneratedMessage {
  factory GetProfileReq({
    $fixnum.Int64? uid,
  }) {
    final result = create();
    if (uid != null) result.uid = uid;
    return result;
  }

  GetProfileReq._();

  factory GetProfileReq.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory GetProfileReq.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'GetProfileReq',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.user'),
      createEmptyInstance: create)
    ..aInt64(1, _omitFieldNames ? '' : 'uid')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GetProfileReq clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GetProfileReq copyWith(void Function(GetProfileReq) updates) =>
      super.copyWith((message) => updates(message as GetProfileReq))
          as GetProfileReq;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static GetProfileReq create() => GetProfileReq._();
  @$core.override
  GetProfileReq createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static GetProfileReq getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<GetProfileReq>(create);
  static GetProfileReq? _defaultInstance;

  @$pb.TagNumber(1)
  $fixnum.Int64 get uid => $_getI64(0);
  @$pb.TagNumber(1)
  set uid($fixnum.Int64 value) => $_setInt64(0, value);
  @$pb.TagNumber(1)
  $core.bool hasUid() => $_has(0);
  @$pb.TagNumber(1)
  void clearUid() => $_clearField(1);
}

/// 用户公开资料响应
class GetProfileResp extends $pb.GeneratedMessage {
  factory GetProfileResp({
    $fixnum.Int64? uid,
    $core.String? username,
    $core.String? displayName,
    $core.String? avatarUrl,
    $core.int? gender,
    $core.String? bio,
    $fixnum.Int64? createdAt,
  }) {
    final result = create();
    if (uid != null) result.uid = uid;
    if (username != null) result.username = username;
    if (displayName != null) result.displayName = displayName;
    if (avatarUrl != null) result.avatarUrl = avatarUrl;
    if (gender != null) result.gender = gender;
    if (bio != null) result.bio = bio;
    if (createdAt != null) result.createdAt = createdAt;
    return result;
  }

  GetProfileResp._();

  factory GetProfileResp.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory GetProfileResp.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'GetProfileResp',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.user'),
      createEmptyInstance: create)
    ..aInt64(1, _omitFieldNames ? '' : 'uid')
    ..aOS(2, _omitFieldNames ? '' : 'username')
    ..aOS(3, _omitFieldNames ? '' : 'displayName')
    ..aOS(4, _omitFieldNames ? '' : 'avatarUrl')
    ..aI(5, _omitFieldNames ? '' : 'gender')
    ..aOS(6, _omitFieldNames ? '' : 'bio')
    ..aInt64(7, _omitFieldNames ? '' : 'createdAt')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GetProfileResp clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GetProfileResp copyWith(void Function(GetProfileResp) updates) =>
      super.copyWith((message) => updates(message as GetProfileResp))
          as GetProfileResp;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static GetProfileResp create() => GetProfileResp._();
  @$core.override
  GetProfileResp createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static GetProfileResp getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<GetProfileResp>(create);
  static GetProfileResp? _defaultInstance;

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
  $core.int get gender => $_getIZ(4);
  @$pb.TagNumber(5)
  set gender($core.int value) => $_setSignedInt32(4, value);
  @$pb.TagNumber(5)
  $core.bool hasGender() => $_has(4);
  @$pb.TagNumber(5)
  void clearGender() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.String get bio => $_getSZ(5);
  @$pb.TagNumber(6)
  set bio($core.String value) => $_setString(5, value);
  @$pb.TagNumber(6)
  $core.bool hasBio() => $_has(5);
  @$pb.TagNumber(6)
  void clearBio() => $_clearField(6);

  @$pb.TagNumber(7)
  $fixnum.Int64 get createdAt => $_getI64(6);
  @$pb.TagNumber(7)
  set createdAt($fixnum.Int64 value) => $_setInt64(6, value);
  @$pb.TagNumber(7)
  $core.bool hasCreatedAt() => $_has(6);
  @$pb.TagNumber(7)
  void clearCreatedAt() => $_clearField(7);
}

/// ---- user/batchGet ----
/// 批量查询用户简要信息
class BatchIdRequest extends $pb.GeneratedMessage {
  factory BatchIdRequest({
    $core.Iterable<$fixnum.Int64>? uids,
  }) {
    final result = create();
    if (uids != null) result.uids.addAll(uids);
    return result;
  }

  BatchIdRequest._();

  factory BatchIdRequest.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory BatchIdRequest.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'BatchIdRequest',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.user'),
      createEmptyInstance: create)
    ..p<$fixnum.Int64>(1, _omitFieldNames ? '' : 'uids', $pb.PbFieldType.K6)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  BatchIdRequest clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  BatchIdRequest copyWith(void Function(BatchIdRequest) updates) =>
      super.copyWith((message) => updates(message as BatchIdRequest))
          as BatchIdRequest;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static BatchIdRequest create() => BatchIdRequest._();
  @$core.override
  BatchIdRequest createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static BatchIdRequest getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<BatchIdRequest>(create);
  static BatchIdRequest? _defaultInstance;

  @$pb.TagNumber(1)
  $pb.PbList<$fixnum.Int64> get uids => $_getList(0);
}

/// 批量用户简要信息响应
class BatchGetUserResp extends $pb.GeneratedMessage {
  factory BatchGetUserResp({
    $core.Iterable<UserBrief>? users,
  }) {
    final result = create();
    if (users != null) result.users.addAll(users);
    return result;
  }

  BatchGetUserResp._();

  factory BatchGetUserResp.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory BatchGetUserResp.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'BatchGetUserResp',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.user'),
      createEmptyInstance: create)
    ..pPM<UserBrief>(1, _omitFieldNames ? '' : 'users',
        subBuilder: UserBrief.create)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  BatchGetUserResp clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  BatchGetUserResp copyWith(void Function(BatchGetUserResp) updates) =>
      super.copyWith((message) => updates(message as BatchGetUserResp))
          as BatchGetUserResp;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static BatchGetUserResp create() => BatchGetUserResp._();
  @$core.override
  BatchGetUserResp createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static BatchGetUserResp getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<BatchGetUserResp>(create);
  static BatchGetUserResp? _defaultInstance;

  @$pb.TagNumber(1)
  $pb.PbList<UserBrief> get users => $_getList(0);
}

/// ---- user/batchGetStatus ----
/// 批量查询用户在线状态
class BatchGetStatusResp extends $pb.GeneratedMessage {
  factory BatchGetStatusResp({
    $core.Iterable<UserOnlineStatus>? statuses,
  }) {
    final result = create();
    if (statuses != null) result.statuses.addAll(statuses);
    return result;
  }

  BatchGetStatusResp._();

  factory BatchGetStatusResp.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory BatchGetStatusResp.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'BatchGetStatusResp',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.user'),
      createEmptyInstance: create)
    ..pPM<UserOnlineStatus>(1, _omitFieldNames ? '' : 'statuses',
        subBuilder: UserOnlineStatus.create)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  BatchGetStatusResp clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  BatchGetStatusResp copyWith(void Function(BatchGetStatusResp) updates) =>
      super.copyWith((message) => updates(message as BatchGetStatusResp))
          as BatchGetStatusResp;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static BatchGetStatusResp create() => BatchGetStatusResp._();
  @$core.override
  BatchGetStatusResp createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static BatchGetStatusResp getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<BatchGetStatusResp>(create);
  static BatchGetStatusResp? _defaultInstance;

  @$pb.TagNumber(1)
  $pb.PbList<UserOnlineStatus> get statuses => $_getList(0);
}

/// ---- user/setPrivacy ----
/// 设置隐私选项
/// 此接口响应不包含业务数据（无 result 字段），仅通过 Response.code 和 Response.msg 表示操作结果；
/// 隐私设置变更后会通过 PUSH 推送状态变更通知（StatusChangedPayload）
class SetPrivacyReq extends $pb.GeneratedMessage {
  factory SetPrivacyReq({
    $core.bool? hideOnlineStatus,
    FriendApprovalMode? friendApproval,
  }) {
    final result = create();
    if (hideOnlineStatus != null) result.hideOnlineStatus = hideOnlineStatus;
    if (friendApproval != null) result.friendApproval = friendApproval;
    return result;
  }

  SetPrivacyReq._();

  factory SetPrivacyReq.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory SetPrivacyReq.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'SetPrivacyReq',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.user'),
      createEmptyInstance: create)
    ..aOB(1, _omitFieldNames ? '' : 'hideOnlineStatus')
    ..aE<FriendApprovalMode>(2, _omitFieldNames ? '' : 'friendApproval',
        enumValues: FriendApprovalMode.values)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  SetPrivacyReq clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  SetPrivacyReq copyWith(void Function(SetPrivacyReq) updates) =>
      super.copyWith((message) => updates(message as SetPrivacyReq))
          as SetPrivacyReq;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static SetPrivacyReq create() => SetPrivacyReq._();
  @$core.override
  SetPrivacyReq createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static SetPrivacyReq getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<SetPrivacyReq>(create);
  static SetPrivacyReq? _defaultInstance;

  @$pb.TagNumber(1)
  $core.bool get hideOnlineStatus => $_getBF(0);
  @$pb.TagNumber(1)
  set hideOnlineStatus($core.bool value) => $_setBool(0, value);
  @$pb.TagNumber(1)
  $core.bool hasHideOnlineStatus() => $_has(0);
  @$pb.TagNumber(1)
  void clearHideOnlineStatus() => $_clearField(1);

  @$pb.TagNumber(2)
  FriendApprovalMode get friendApproval => $_getN(1);
  @$pb.TagNumber(2)
  set friendApproval(FriendApprovalMode value) => $_setField(2, value);
  @$pb.TagNumber(2)
  $core.bool hasFriendApproval() => $_has(1);
  @$pb.TagNumber(2)
  void clearFriendApproval() => $_clearField(2);
}

/// ---- user/getPrivacy ----
/// 获取隐私选项请求（空消息，userId 由服务端从 Session 中获取）
class GetPrivacyReq extends $pb.GeneratedMessage {
  factory GetPrivacyReq() => create();

  GetPrivacyReq._();

  factory GetPrivacyReq.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory GetPrivacyReq.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'GetPrivacyReq',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.user'),
      createEmptyInstance: create)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GetPrivacyReq clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GetPrivacyReq copyWith(void Function(GetPrivacyReq) updates) =>
      super.copyWith((message) => updates(message as GetPrivacyReq))
          as GetPrivacyReq;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static GetPrivacyReq create() => GetPrivacyReq._();
  @$core.override
  GetPrivacyReq createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static GetPrivacyReq getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<GetPrivacyReq>(create);
  static GetPrivacyReq? _defaultInstance;
}

/// 获取隐私选项响应
class GetPrivacyResp extends $pb.GeneratedMessage {
  factory GetPrivacyResp({
    $core.bool? hideOnlineStatus,
    FriendApprovalMode? friendApproval,
  }) {
    final result = create();
    if (hideOnlineStatus != null) result.hideOnlineStatus = hideOnlineStatus;
    if (friendApproval != null) result.friendApproval = friendApproval;
    return result;
  }

  GetPrivacyResp._();

  factory GetPrivacyResp.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory GetPrivacyResp.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'GetPrivacyResp',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.user'),
      createEmptyInstance: create)
    ..aOB(1, _omitFieldNames ? '' : 'hideOnlineStatus')
    ..aE<FriendApprovalMode>(2, _omitFieldNames ? '' : 'friendApproval',
        enumValues: FriendApprovalMode.values)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GetPrivacyResp clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GetPrivacyResp copyWith(void Function(GetPrivacyResp) updates) =>
      super.copyWith((message) => updates(message as GetPrivacyResp))
          as GetPrivacyResp;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static GetPrivacyResp create() => GetPrivacyResp._();
  @$core.override
  GetPrivacyResp createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static GetPrivacyResp getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<GetPrivacyResp>(create);
  static GetPrivacyResp? _defaultInstance;

  @$pb.TagNumber(1)
  $core.bool get hideOnlineStatus => $_getBF(0);
  @$pb.TagNumber(1)
  set hideOnlineStatus($core.bool value) => $_setBool(0, value);
  @$pb.TagNumber(1)
  $core.bool hasHideOnlineStatus() => $_has(0);
  @$pb.TagNumber(1)
  void clearHideOnlineStatus() => $_clearField(1);

  @$pb.TagNumber(2)
  FriendApprovalMode get friendApproval => $_getN(1);
  @$pb.TagNumber(2)
  set friendApproval(FriendApprovalMode value) => $_setField(2, value);
  @$pb.TagNumber(2)
  $core.bool hasFriendApproval() => $_has(1);
  @$pb.TagNumber(2)
  void clearFriendApproval() => $_clearField(2);
}

/// ---- user/logout ----
/// 退出登录请求（空消息，userId/token 由服务端从 Session 中获取）
/// 此接口响应不包含业务数据（无 result 字段），仅通过 Response.code 和 Response.msg 表示操作结果；
/// 登出成功后服务端主动注销当前 Session（L1+L2+设备类型映射全清），并向本连接推送 LOGOUT(DISCONNECT) 后关闭连接，
/// 客户端收到后应主动重建 gRPC 流并以新账号登录（即“切换账号 = 关闭旧流 + 新流登录”）。
class LogoutReq extends $pb.GeneratedMessage {
  factory LogoutReq() => create();

  LogoutReq._();

  factory LogoutReq.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory LogoutReq.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'LogoutReq',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.user'),
      createEmptyInstance: create)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  LogoutReq clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  LogoutReq copyWith(void Function(LogoutReq) updates) =>
      super.copyWith((message) => updates(message as LogoutReq)) as LogoutReq;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static LogoutReq create() => LogoutReq._();
  @$core.override
  LogoutReq createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static LogoutReq getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<LogoutReq>(create);
  static LogoutReq? _defaultInstance;
}

/// 用户简要信息（多接口复用）
class UserBrief extends $pb.GeneratedMessage {
  factory UserBrief({
    $fixnum.Int64? uid,
    $core.String? username,
    $core.String? displayName,
    $core.String? avatarUrl,
    $fixnum.Int64? createdAt,
  }) {
    final result = create();
    if (uid != null) result.uid = uid;
    if (username != null) result.username = username;
    if (displayName != null) result.displayName = displayName;
    if (avatarUrl != null) result.avatarUrl = avatarUrl;
    if (createdAt != null) result.createdAt = createdAt;
    return result;
  }

  UserBrief._();

  factory UserBrief.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory UserBrief.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'UserBrief',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.user'),
      createEmptyInstance: create)
    ..aInt64(1, _omitFieldNames ? '' : 'uid')
    ..aOS(2, _omitFieldNames ? '' : 'username')
    ..aOS(3, _omitFieldNames ? '' : 'displayName')
    ..aOS(4, _omitFieldNames ? '' : 'avatarUrl')
    ..aInt64(5, _omitFieldNames ? '' : 'createdAt')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  UserBrief clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  UserBrief copyWith(void Function(UserBrief) updates) =>
      super.copyWith((message) => updates(message as UserBrief)) as UserBrief;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static UserBrief create() => UserBrief._();
  @$core.override
  UserBrief createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static UserBrief getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<UserBrief>(create);
  static UserBrief? _defaultInstance;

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
  $fixnum.Int64 get createdAt => $_getI64(4);
  @$pb.TagNumber(5)
  set createdAt($fixnum.Int64 value) => $_setInt64(4, value);
  @$pb.TagNumber(5)
  $core.bool hasCreatedAt() => $_has(4);
  @$pb.TagNumber(5)
  void clearCreatedAt() => $_clearField(5);
}

/// 在线状态
class UserOnlineStatus extends $pb.GeneratedMessage {
  factory UserOnlineStatus({
    $fixnum.Int64? uid,
    $core.int? status,
    $fixnum.Int64? lastActiveAt,
  }) {
    final result = create();
    if (uid != null) result.uid = uid;
    if (status != null) result.status = status;
    if (lastActiveAt != null) result.lastActiveAt = lastActiveAt;
    return result;
  }

  UserOnlineStatus._();

  factory UserOnlineStatus.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory UserOnlineStatus.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'UserOnlineStatus',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.user'),
      createEmptyInstance: create)
    ..aInt64(1, _omitFieldNames ? '' : 'uid')
    ..aI(2, _omitFieldNames ? '' : 'status')
    ..aInt64(3, _omitFieldNames ? '' : 'lastActiveAt')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  UserOnlineStatus clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  UserOnlineStatus copyWith(void Function(UserOnlineStatus) updates) =>
      super.copyWith((message) => updates(message as UserOnlineStatus))
          as UserOnlineStatus;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static UserOnlineStatus create() => UserOnlineStatus._();
  @$core.override
  UserOnlineStatus createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static UserOnlineStatus getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<UserOnlineStatus>(create);
  static UserOnlineStatus? _defaultInstance;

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

  @$pb.TagNumber(3)
  $fixnum.Int64 get lastActiveAt => $_getI64(2);
  @$pb.TagNumber(3)
  set lastActiveAt($fixnum.Int64 value) => $_setInt64(2, value);
  @$pb.TagNumber(3)
  $core.bool hasLastActiveAt() => $_has(2);
  @$pb.TagNumber(3)
  void clearLastActiveAt() => $_clearField(3);
}

const $core.bool _omitFieldNames =
    $core.bool.fromEnvironment('protobuf.omit_field_names');
const $core.bool _omitMessageNames =
    $core.bool.fromEnvironment('protobuf.omit_message_names');
