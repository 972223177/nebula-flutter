// This is a generated file - do not edit.
//
// Generated from nebula/admin.proto.

// @dart = 3.3

// ignore_for_file: annotate_overrides, camel_case_types, comment_references
// ignore_for_file: constant_identifier_names
// ignore_for_file: curly_braces_in_flow_control_structures
// ignore_for_file: deprecated_member_use_from_same_package, library_prefixes
// ignore_for_file: non_constant_identifier_names, prefer_relative_imports

import 'dart:core' as $core;

import 'package:fixnum/fixnum.dart' as $fixnum;
import 'package:protobuf/protobuf.dart' as $pb;

import 'admin.pbenum.dart';

export 'package:protobuf/protobuf.dart' show GeneratedMessageGenericExtensions;

export 'admin.pbenum.dart';

/// ---- admin/dead_letters 死信查询 ----
/// 死信查询请求：分页查询死信记录，可选按状态过滤
class DeadLetterQueryReq extends $pb.GeneratedMessage {
  factory DeadLetterQueryReq({
    $core.int? page,
    $core.int? pageSize,
    DeadLetterStatus? status,
  }) {
    final result = create();
    if (page != null) result.page = page;
    if (pageSize != null) result.pageSize = pageSize;
    if (status != null) result.status = status;
    return result;
  }

  DeadLetterQueryReq._();

  factory DeadLetterQueryReq.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory DeadLetterQueryReq.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'DeadLetterQueryReq',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.admin'),
      createEmptyInstance: create)
    ..aI(1, _omitFieldNames ? '' : 'page')
    ..aI(2, _omitFieldNames ? '' : 'pageSize')
    ..aE<DeadLetterStatus>(3, _omitFieldNames ? '' : 'status',
        enumValues: DeadLetterStatus.values)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  DeadLetterQueryReq clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  DeadLetterQueryReq copyWith(void Function(DeadLetterQueryReq) updates) =>
      super.copyWith((message) => updates(message as DeadLetterQueryReq))
          as DeadLetterQueryReq;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static DeadLetterQueryReq create() => DeadLetterQueryReq._();
  @$core.override
  DeadLetterQueryReq createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static DeadLetterQueryReq getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<DeadLetterQueryReq>(create);
  static DeadLetterQueryReq? _defaultInstance;

  @$pb.TagNumber(1)
  $core.int get page => $_getIZ(0);
  @$pb.TagNumber(1)
  set page($core.int value) => $_setSignedInt32(0, value);
  @$pb.TagNumber(1)
  $core.bool hasPage() => $_has(0);
  @$pb.TagNumber(1)
  void clearPage() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.int get pageSize => $_getIZ(1);
  @$pb.TagNumber(2)
  set pageSize($core.int value) => $_setSignedInt32(1, value);
  @$pb.TagNumber(2)
  $core.bool hasPageSize() => $_has(1);
  @$pb.TagNumber(2)
  void clearPageSize() => $_clearField(2);

  @$pb.TagNumber(3)
  DeadLetterStatus get status => $_getN(2);
  @$pb.TagNumber(3)
  set status(DeadLetterStatus value) => $_setField(3, value);
  @$pb.TagNumber(3)
  $core.bool hasStatus() => $_has(2);
  @$pb.TagNumber(3)
  void clearStatus() => $_clearField(3);
}

/// 死信查询响应
class DeadLetterQueryResp extends $pb.GeneratedMessage {
  factory DeadLetterQueryResp({
    $core.Iterable<DeadLetterItem>? items,
    $core.int? total,
  }) {
    final result = create();
    if (items != null) result.items.addAll(items);
    if (total != null) result.total = total;
    return result;
  }

  DeadLetterQueryResp._();

  factory DeadLetterQueryResp.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory DeadLetterQueryResp.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'DeadLetterQueryResp',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.admin'),
      createEmptyInstance: create)
    ..pPM<DeadLetterItem>(1, _omitFieldNames ? '' : 'items',
        subBuilder: DeadLetterItem.create)
    ..aI(2, _omitFieldNames ? '' : 'total')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  DeadLetterQueryResp clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  DeadLetterQueryResp copyWith(void Function(DeadLetterQueryResp) updates) =>
      super.copyWith((message) => updates(message as DeadLetterQueryResp))
          as DeadLetterQueryResp;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static DeadLetterQueryResp create() => DeadLetterQueryResp._();
  @$core.override
  DeadLetterQueryResp createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static DeadLetterQueryResp getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<DeadLetterQueryResp>(create);
  static DeadLetterQueryResp? _defaultInstance;

  @$pb.TagNumber(1)
  $pb.PbList<DeadLetterItem> get items => $_getList(0);

  @$pb.TagNumber(2)
  $core.int get total => $_getIZ(1);
  @$pb.TagNumber(2)
  set total($core.int value) => $_setSignedInt32(1, value);
  @$pb.TagNumber(2)
  $core.bool hasTotal() => $_has(1);
  @$pb.TagNumber(2)
  void clearTotal() => $_clearField(2);
}

/// 死信记录项
class DeadLetterItem extends $pb.GeneratedMessage {
  factory DeadLetterItem({
    $fixnum.Int64? id,
    $fixnum.Int64? msgId,
    $core.String? conversationId,
    $fixnum.Int64? senderUid,
    $core.String? failReason,
    $core.int? failCount,
    DeadLetterStatus? status,
    $fixnum.Int64? createdAt,
  }) {
    final result = create();
    if (id != null) result.id = id;
    if (msgId != null) result.msgId = msgId;
    if (conversationId != null) result.conversationId = conversationId;
    if (senderUid != null) result.senderUid = senderUid;
    if (failReason != null) result.failReason = failReason;
    if (failCount != null) result.failCount = failCount;
    if (status != null) result.status = status;
    if (createdAt != null) result.createdAt = createdAt;
    return result;
  }

  DeadLetterItem._();

  factory DeadLetterItem.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory DeadLetterItem.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'DeadLetterItem',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.admin'),
      createEmptyInstance: create)
    ..aInt64(1, _omitFieldNames ? '' : 'id')
    ..aInt64(2, _omitFieldNames ? '' : 'msgId')
    ..aOS(3, _omitFieldNames ? '' : 'conversationId')
    ..aInt64(4, _omitFieldNames ? '' : 'senderUid')
    ..aOS(5, _omitFieldNames ? '' : 'failReason')
    ..aI(6, _omitFieldNames ? '' : 'failCount')
    ..aE<DeadLetterStatus>(7, _omitFieldNames ? '' : 'status',
        enumValues: DeadLetterStatus.values)
    ..aInt64(8, _omitFieldNames ? '' : 'createdAt')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  DeadLetterItem clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  DeadLetterItem copyWith(void Function(DeadLetterItem) updates) =>
      super.copyWith((message) => updates(message as DeadLetterItem))
          as DeadLetterItem;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static DeadLetterItem create() => DeadLetterItem._();
  @$core.override
  DeadLetterItem createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static DeadLetterItem getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<DeadLetterItem>(create);
  static DeadLetterItem? _defaultInstance;

  @$pb.TagNumber(1)
  $fixnum.Int64 get id => $_getI64(0);
  @$pb.TagNumber(1)
  set id($fixnum.Int64 value) => $_setInt64(0, value);
  @$pb.TagNumber(1)
  $core.bool hasId() => $_has(0);
  @$pb.TagNumber(1)
  void clearId() => $_clearField(1);

  @$pb.TagNumber(2)
  $fixnum.Int64 get msgId => $_getI64(1);
  @$pb.TagNumber(2)
  set msgId($fixnum.Int64 value) => $_setInt64(1, value);
  @$pb.TagNumber(2)
  $core.bool hasMsgId() => $_has(1);
  @$pb.TagNumber(2)
  void clearMsgId() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get conversationId => $_getSZ(2);
  @$pb.TagNumber(3)
  set conversationId($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasConversationId() => $_has(2);
  @$pb.TagNumber(3)
  void clearConversationId() => $_clearField(3);

  @$pb.TagNumber(4)
  $fixnum.Int64 get senderUid => $_getI64(3);
  @$pb.TagNumber(4)
  set senderUid($fixnum.Int64 value) => $_setInt64(3, value);
  @$pb.TagNumber(4)
  $core.bool hasSenderUid() => $_has(3);
  @$pb.TagNumber(4)
  void clearSenderUid() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.String get failReason => $_getSZ(4);
  @$pb.TagNumber(5)
  set failReason($core.String value) => $_setString(4, value);
  @$pb.TagNumber(5)
  $core.bool hasFailReason() => $_has(4);
  @$pb.TagNumber(5)
  void clearFailReason() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.int get failCount => $_getIZ(5);
  @$pb.TagNumber(6)
  set failCount($core.int value) => $_setSignedInt32(5, value);
  @$pb.TagNumber(6)
  $core.bool hasFailCount() => $_has(5);
  @$pb.TagNumber(6)
  void clearFailCount() => $_clearField(6);

  @$pb.TagNumber(7)
  DeadLetterStatus get status => $_getN(6);
  @$pb.TagNumber(7)
  set status(DeadLetterStatus value) => $_setField(7, value);
  @$pb.TagNumber(7)
  $core.bool hasStatus() => $_has(6);
  @$pb.TagNumber(7)
  void clearStatus() => $_clearField(7);

  @$pb.TagNumber(8)
  $fixnum.Int64 get createdAt => $_getI64(7);
  @$pb.TagNumber(8)
  set createdAt($fixnum.Int64 value) => $_setInt64(7, value);
  @$pb.TagNumber(8)
  $core.bool hasCreatedAt() => $_has(7);
  @$pb.TagNumber(8)
  void clearCreatedAt() => $_clearField(8);
}

/// ---- admin/retry_dead_letter 手动重试 ----
/// 手动重试死信请求
class RetryDeadLetterReq extends $pb.GeneratedMessage {
  factory RetryDeadLetterReq({
    $fixnum.Int64? deadLetterId,
  }) {
    final result = create();
    if (deadLetterId != null) result.deadLetterId = deadLetterId;
    return result;
  }

  RetryDeadLetterReq._();

  factory RetryDeadLetterReq.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory RetryDeadLetterReq.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'RetryDeadLetterReq',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.admin'),
      createEmptyInstance: create)
    ..aInt64(1, _omitFieldNames ? '' : 'deadLetterId')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  RetryDeadLetterReq clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  RetryDeadLetterReq copyWith(void Function(RetryDeadLetterReq) updates) =>
      super.copyWith((message) => updates(message as RetryDeadLetterReq))
          as RetryDeadLetterReq;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static RetryDeadLetterReq create() => RetryDeadLetterReq._();
  @$core.override
  RetryDeadLetterReq createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static RetryDeadLetterReq getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<RetryDeadLetterReq>(create);
  static RetryDeadLetterReq? _defaultInstance;

  @$pb.TagNumber(1)
  $fixnum.Int64 get deadLetterId => $_getI64(0);
  @$pb.TagNumber(1)
  set deadLetterId($fixnum.Int64 value) => $_setInt64(0, value);
  @$pb.TagNumber(1)
  $core.bool hasDeadLetterId() => $_has(0);
  @$pb.TagNumber(1)
  void clearDeadLetterId() => $_clearField(1);
}

/// 手动重试死信响应
class RetryDeadLetterResp extends $pb.GeneratedMessage {
  factory RetryDeadLetterResp({
    $core.bool? success,
  }) {
    final result = create();
    if (success != null) result.success = success;
    return result;
  }

  RetryDeadLetterResp._();

  factory RetryDeadLetterResp.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory RetryDeadLetterResp.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'RetryDeadLetterResp',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.admin'),
      createEmptyInstance: create)
    ..aOB(1, _omitFieldNames ? '' : 'success')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  RetryDeadLetterResp clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  RetryDeadLetterResp copyWith(void Function(RetryDeadLetterResp) updates) =>
      super.copyWith((message) => updates(message as RetryDeadLetterResp))
          as RetryDeadLetterResp;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static RetryDeadLetterResp create() => RetryDeadLetterResp._();
  @$core.override
  RetryDeadLetterResp createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static RetryDeadLetterResp getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<RetryDeadLetterResp>(create);
  static RetryDeadLetterResp? _defaultInstance;

  @$pb.TagNumber(1)
  $core.bool get success => $_getBF(0);
  @$pb.TagNumber(1)
  set success($core.bool value) => $_setBool(0, value);
  @$pb.TagNumber(1)
  $core.bool hasSuccess() => $_has(0);
  @$pb.TagNumber(1)
  void clearSuccess() => $_clearField(1);
}

const $core.bool _omitFieldNames =
    $core.bool.fromEnvironment('protobuf.omit_field_names');
const $core.bool _omitMessageNames =
    $core.bool.fromEnvironment('protobuf.omit_message_names');
