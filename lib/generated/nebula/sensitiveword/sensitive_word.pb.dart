// This is a generated file - do not edit.
//
// Generated from nebula/sensitiveword/sensitive_word.proto.

// @dart = 3.3

// ignore_for_file: annotate_overrides, camel_case_types, comment_references
// ignore_for_file: constant_identifier_names
// ignore_for_file: curly_braces_in_flow_control_structures
// ignore_for_file: deprecated_member_use_from_same_package, library_prefixes
// ignore_for_file: non_constant_identifier_names, prefer_relative_imports

import 'dart:core' as $core;

import 'package:fixnum/fixnum.dart' as $fixnum;
import 'package:protobuf/protobuf.dart' as $pb;

export 'package:protobuf/protobuf.dart' show GeneratedMessageGenericExtensions;

/// ---- system/sensitive-word/download 词库下载（分页）----
/// 客户端启动后调用此接口拉取敏感词列表，用于在本地构建过滤结构。
/// 词库可能较大，采用分页拉取，客户端根据 has_more 循环翻页直到取完。
class SensitiveWordDownloadReq extends $pb.GeneratedMessage {
  factory SensitiveWordDownloadReq({
    $core.int? offset,
    $core.int? limit,
  }) {
    final result = create();
    if (offset != null) result.offset = offset;
    if (limit != null) result.limit = limit;
    return result;
  }

  SensitiveWordDownloadReq._();

  factory SensitiveWordDownloadReq.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory SensitiveWordDownloadReq.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'SensitiveWordDownloadReq',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.sensitiveword'),
      createEmptyInstance: create)
    ..aI(1, _omitFieldNames ? '' : 'offset')
    ..aI(2, _omitFieldNames ? '' : 'limit')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  SensitiveWordDownloadReq clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  SensitiveWordDownloadReq copyWith(
          void Function(SensitiveWordDownloadReq) updates) =>
      super.copyWith((message) => updates(message as SensitiveWordDownloadReq))
          as SensitiveWordDownloadReq;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static SensitiveWordDownloadReq create() => SensitiveWordDownloadReq._();
  @$core.override
  SensitiveWordDownloadReq createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static SensitiveWordDownloadReq getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<SensitiveWordDownloadReq>(create);
  static SensitiveWordDownloadReq? _defaultInstance;

  @$pb.TagNumber(1)
  $core.int get offset => $_getIZ(0);
  @$pb.TagNumber(1)
  set offset($core.int value) => $_setSignedInt32(0, value);
  @$pb.TagNumber(1)
  $core.bool hasOffset() => $_has(0);
  @$pb.TagNumber(1)
  void clearOffset() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.int get limit => $_getIZ(1);
  @$pb.TagNumber(2)
  set limit($core.int value) => $_setSignedInt32(1, value);
  @$pb.TagNumber(2)
  $core.bool hasLimit() => $_has(1);
  @$pb.TagNumber(2)
  void clearLimit() => $_clearField(2);
}

class SensitiveWordDownloadResp extends $pb.GeneratedMessage {
  factory SensitiveWordDownloadResp({
    $core.Iterable<$core.String>? words,
    $core.int? total,
    $core.String? version,
    $core.bool? hasMore,
  }) {
    final result = create();
    if (words != null) result.words.addAll(words);
    if (total != null) result.total = total;
    if (version != null) result.version = version;
    if (hasMore != null) result.hasMore = hasMore;
    return result;
  }

  SensitiveWordDownloadResp._();

  factory SensitiveWordDownloadResp.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory SensitiveWordDownloadResp.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'SensitiveWordDownloadResp',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.sensitiveword'),
      createEmptyInstance: create)
    ..pPS(1, _omitFieldNames ? '' : 'words')
    ..aI(2, _omitFieldNames ? '' : 'total')
    ..aOS(3, _omitFieldNames ? '' : 'version')
    ..aOB(4, _omitFieldNames ? '' : 'hasMore')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  SensitiveWordDownloadResp clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  SensitiveWordDownloadResp copyWith(
          void Function(SensitiveWordDownloadResp) updates) =>
      super.copyWith((message) => updates(message as SensitiveWordDownloadResp))
          as SensitiveWordDownloadResp;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static SensitiveWordDownloadResp create() => SensitiveWordDownloadResp._();
  @$core.override
  SensitiveWordDownloadResp createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static SensitiveWordDownloadResp getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<SensitiveWordDownloadResp>(create);
  static SensitiveWordDownloadResp? _defaultInstance;

  @$pb.TagNumber(1)
  $pb.PbList<$core.String> get words => $_getList(0);

  @$pb.TagNumber(2)
  $core.int get total => $_getIZ(1);
  @$pb.TagNumber(2)
  set total($core.int value) => $_setSignedInt32(1, value);
  @$pb.TagNumber(2)
  $core.bool hasTotal() => $_has(1);
  @$pb.TagNumber(2)
  void clearTotal() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get version => $_getSZ(2);
  @$pb.TagNumber(3)
  set version($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasVersion() => $_has(2);
  @$pb.TagNumber(3)
  void clearVersion() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.bool get hasMore => $_getBF(3);
  @$pb.TagNumber(4)
  set hasMore($core.bool value) => $_setBool(3, value);
  @$pb.TagNumber(4)
  $core.bool hasHasMore() => $_has(3);
  @$pb.TagNumber(4)
  void clearHasMore() => $_clearField(4);
}

/// ---- admin/sensitive-word/reload 手动重载 ----
/// 强制从源（Gitee）重新拉取词库并重建内存匹配器，成功后向所有在线客户端 PUSH 更新通知。
/// 源不可达或返回为空时返回错误（SENSITIVE_WORD_FETCH_FAILED），不影响现有词库。
/// 此接口响应包含业务数据（版本信息），因此定义 Resp。
class SensitiveWordReloadReq extends $pb.GeneratedMessage {
  factory SensitiveWordReloadReq() => create();

  SensitiveWordReloadReq._();

  factory SensitiveWordReloadReq.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory SensitiveWordReloadReq.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'SensitiveWordReloadReq',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.sensitiveword'),
      createEmptyInstance: create)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  SensitiveWordReloadReq clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  SensitiveWordReloadReq copyWith(
          void Function(SensitiveWordReloadReq) updates) =>
      super.copyWith((message) => updates(message as SensitiveWordReloadReq))
          as SensitiveWordReloadReq;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static SensitiveWordReloadReq create() => SensitiveWordReloadReq._();
  @$core.override
  SensitiveWordReloadReq createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static SensitiveWordReloadReq getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<SensitiveWordReloadReq>(create);
  static SensitiveWordReloadReq? _defaultInstance;
}

class SensitiveWordReloadResp extends $pb.GeneratedMessage {
  factory SensitiveWordReloadResp({
    $core.bool? success,
    $core.int? wordCount,
    $core.String? version,
    $fixnum.Int64? reloadedAt,
  }) {
    final result = create();
    if (success != null) result.success = success;
    if (wordCount != null) result.wordCount = wordCount;
    if (version != null) result.version = version;
    if (reloadedAt != null) result.reloadedAt = reloadedAt;
    return result;
  }

  SensitiveWordReloadResp._();

  factory SensitiveWordReloadResp.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory SensitiveWordReloadResp.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'SensitiveWordReloadResp',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.sensitiveword'),
      createEmptyInstance: create)
    ..aOB(1, _omitFieldNames ? '' : 'success')
    ..aI(2, _omitFieldNames ? '' : 'wordCount')
    ..aOS(3, _omitFieldNames ? '' : 'version')
    ..aInt64(4, _omitFieldNames ? '' : 'reloadedAt')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  SensitiveWordReloadResp clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  SensitiveWordReloadResp copyWith(
          void Function(SensitiveWordReloadResp) updates) =>
      super.copyWith((message) => updates(message as SensitiveWordReloadResp))
          as SensitiveWordReloadResp;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static SensitiveWordReloadResp create() => SensitiveWordReloadResp._();
  @$core.override
  SensitiveWordReloadResp createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static SensitiveWordReloadResp getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<SensitiveWordReloadResp>(create);
  static SensitiveWordReloadResp? _defaultInstance;

  @$pb.TagNumber(1)
  $core.bool get success => $_getBF(0);
  @$pb.TagNumber(1)
  set success($core.bool value) => $_setBool(0, value);
  @$pb.TagNumber(1)
  $core.bool hasSuccess() => $_has(0);
  @$pb.TagNumber(1)
  void clearSuccess() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.int get wordCount => $_getIZ(1);
  @$pb.TagNumber(2)
  set wordCount($core.int value) => $_setSignedInt32(1, value);
  @$pb.TagNumber(2)
  $core.bool hasWordCount() => $_has(1);
  @$pb.TagNumber(2)
  void clearWordCount() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get version => $_getSZ(2);
  @$pb.TagNumber(3)
  set version($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasVersion() => $_has(2);
  @$pb.TagNumber(3)
  void clearVersion() => $_clearField(3);

  @$pb.TagNumber(4)
  $fixnum.Int64 get reloadedAt => $_getI64(3);
  @$pb.TagNumber(4)
  set reloadedAt($fixnum.Int64 value) => $_setInt64(3, value);
  @$pb.TagNumber(4)
  $core.bool hasReloadedAt() => $_has(3);
  @$pb.TagNumber(4)
  void clearReloadedAt() => $_clearField(4);
}

/// ---- PUSH SENSITIVE_WORD_UPDATED 推送通知 payload ----
/// 服务端词库重载成功后，主动推送此事件给所有在线客户端，客户端收到后重新调用 download 接口。
class SensitiveWordUpdatedPayload extends $pb.GeneratedMessage {
  factory SensitiveWordUpdatedPayload({
    $core.String? version,
    $core.int? wordCount,
    $fixnum.Int64? updatedAt,
  }) {
    final result = create();
    if (version != null) result.version = version;
    if (wordCount != null) result.wordCount = wordCount;
    if (updatedAt != null) result.updatedAt = updatedAt;
    return result;
  }

  SensitiveWordUpdatedPayload._();

  factory SensitiveWordUpdatedPayload.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory SensitiveWordUpdatedPayload.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'SensitiveWordUpdatedPayload',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.sensitiveword'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'version')
    ..aI(2, _omitFieldNames ? '' : 'wordCount')
    ..aInt64(3, _omitFieldNames ? '' : 'updatedAt')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  SensitiveWordUpdatedPayload clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  SensitiveWordUpdatedPayload copyWith(
          void Function(SensitiveWordUpdatedPayload) updates) =>
      super.copyWith(
              (message) => updates(message as SensitiveWordUpdatedPayload))
          as SensitiveWordUpdatedPayload;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static SensitiveWordUpdatedPayload create() =>
      SensitiveWordUpdatedPayload._();
  @$core.override
  SensitiveWordUpdatedPayload createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static SensitiveWordUpdatedPayload getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<SensitiveWordUpdatedPayload>(create);
  static SensitiveWordUpdatedPayload? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get version => $_getSZ(0);
  @$pb.TagNumber(1)
  set version($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasVersion() => $_has(0);
  @$pb.TagNumber(1)
  void clearVersion() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.int get wordCount => $_getIZ(1);
  @$pb.TagNumber(2)
  set wordCount($core.int value) => $_setSignedInt32(1, value);
  @$pb.TagNumber(2)
  $core.bool hasWordCount() => $_has(1);
  @$pb.TagNumber(2)
  void clearWordCount() => $_clearField(2);

  @$pb.TagNumber(3)
  $fixnum.Int64 get updatedAt => $_getI64(2);
  @$pb.TagNumber(3)
  set updatedAt($fixnum.Int64 value) => $_setInt64(2, value);
  @$pb.TagNumber(3)
  $core.bool hasUpdatedAt() => $_has(2);
  @$pb.TagNumber(3)
  void clearUpdatedAt() => $_clearField(3);
}

const $core.bool _omitFieldNames =
    $core.bool.fromEnvironment('protobuf.omit_field_names');
const $core.bool _omitMessageNames =
    $core.bool.fromEnvironment('protobuf.omit_message_names');
