// This is a generated file - do not edit.
//
// Generated from nebula/external/skill_manifest.proto.

// @dart = 3.3

// ignore_for_file: annotate_overrides, camel_case_types, comment_references
// ignore_for_file: constant_identifier_names
// ignore_for_file: curly_braces_in_flow_control_structures
// ignore_for_file: deprecated_member_use_from_same_package, library_prefixes
// ignore_for_file: non_constant_identifier_names, prefer_relative_imports

import 'dart:core' as $core;

import 'package:protobuf/protobuf.dart' as $pb;

export 'package:protobuf/protobuf.dart' show GeneratedMessageGenericExtensions;

/// external/skills/list 请求（按 id 过滤；空=全部，proto3 无 nullable）。
class ListSkillManifestsRequest extends $pb.GeneratedMessage {
  factory ListSkillManifestsRequest({
    $core.Iterable<$core.String>? ids,
  }) {
    final result = create();
    if (ids != null) result.ids.addAll(ids);
    return result;
  }

  ListSkillManifestsRequest._();

  factory ListSkillManifestsRequest.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory ListSkillManifestsRequest.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ListSkillManifestsRequest',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.external'),
      createEmptyInstance: create)
    ..pPS(1, _omitFieldNames ? '' : 'ids')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ListSkillManifestsRequest clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ListSkillManifestsRequest copyWith(
          void Function(ListSkillManifestsRequest) updates) =>
      super.copyWith((message) => updates(message as ListSkillManifestsRequest))
          as ListSkillManifestsRequest;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static ListSkillManifestsRequest create() => ListSkillManifestsRequest._();
  @$core.override
  ListSkillManifestsRequest createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static ListSkillManifestsRequest getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<ListSkillManifestsRequest>(create);
  static ListSkillManifestsRequest? _defaultInstance;

  /// 按 id 过滤（空=全部）
  @$pb.TagNumber(1)
  $pb.PbList<$core.String> get ids => $_getList(0);
}

/// external/skills/list 响应。
class ListSkillManifestsResult extends $pb.GeneratedMessage {
  factory ListSkillManifestsResult({
    $core.Iterable<SkillManifestEntry>? manifests,
    $core.String? skillsVersionHash,
  }) {
    final result = create();
    if (manifests != null) result.manifests.addAll(manifests);
    if (skillsVersionHash != null) result.skillsVersionHash = skillsVersionHash;
    return result;
  }

  ListSkillManifestsResult._();

  factory ListSkillManifestsResult.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory ListSkillManifestsResult.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ListSkillManifestsResult',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.external'),
      createEmptyInstance: create)
    ..pPM<SkillManifestEntry>(1, _omitFieldNames ? '' : 'manifests',
        subBuilder: SkillManifestEntry.create)
    ..aOS(2, _omitFieldNames ? '' : 'skillsVersionHash')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ListSkillManifestsResult clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ListSkillManifestsResult copyWith(
          void Function(ListSkillManifestsResult) updates) =>
      super.copyWith((message) => updates(message as ListSkillManifestsResult))
          as ListSkillManifestsResult;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static ListSkillManifestsResult create() => ListSkillManifestsResult._();
  @$core.override
  ListSkillManifestsResult createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static ListSkillManifestsResult getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<ListSkillManifestsResult>(create);
  static ListSkillManifestsResult? _defaultInstance;

  @$pb.TagNumber(1)
  $pb.PbList<SkillManifestEntry> get manifests => $_getList(0);

  /// 整体内容 hash（客户端比对缓存，复用 tools_version_hash 模式；Phase B1 第二批计算）
  @$pb.TagNumber(2)
  $core.String get skillsVersionHash => $_getSZ(1);
  @$pb.TagNumber(2)
  set skillsVersionHash($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasSkillsVersionHash() => $_has(1);
  @$pb.TagNumber(2)
  void clearSkillsVersionHash() => $_clearField(2);
}

/// external/skills/get 请求（按需拉取单个 manifest；version 空串=最新）。
class GetSkillManifestRequest extends $pb.GeneratedMessage {
  factory GetSkillManifestRequest({
    $core.String? id,
    $core.String? version,
  }) {
    final result = create();
    if (id != null) result.id = id;
    if (version != null) result.version = version;
    return result;
  }

  GetSkillManifestRequest._();

  factory GetSkillManifestRequest.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory GetSkillManifestRequest.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'GetSkillManifestRequest',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.external'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'id')
    ..aOS(2, _omitFieldNames ? '' : 'version')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GetSkillManifestRequest clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GetSkillManifestRequest copyWith(
          void Function(GetSkillManifestRequest) updates) =>
      super.copyWith((message) => updates(message as GetSkillManifestRequest))
          as GetSkillManifestRequest;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static GetSkillManifestRequest create() => GetSkillManifestRequest._();
  @$core.override
  GetSkillManifestRequest createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static GetSkillManifestRequest getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<GetSkillManifestRequest>(create);
  static GetSkillManifestRequest? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get id => $_getSZ(0);
  @$pb.TagNumber(1)
  set id($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasId() => $_has(0);
  @$pb.TagNumber(1)
  void clearId() => $_clearField(1);

  /// 空=最新
  @$pb.TagNumber(2)
  $core.String get version => $_getSZ(1);
  @$pb.TagNumber(2)
  set version($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasVersion() => $_has(1);
  @$pb.TagNumber(2)
  void clearVersion() => $_clearField(2);
}

/// 单个 Skill Manifest 条目，由后端存储 / 下发。
class SkillManifestEntry extends $pb.GeneratedMessage {
  factory SkillManifestEntry({
    $core.String? id,
    $core.String? version,
    $core.String? manifestJson,
    $core.String? signature,
    $core.bool? enabled,
    $core.String? minClientVersion,
  }) {
    final result = create();
    if (id != null) result.id = id;
    if (version != null) result.version = version;
    if (manifestJson != null) result.manifestJson = manifestJson;
    if (signature != null) result.signature = signature;
    if (enabled != null) result.enabled = enabled;
    if (minClientVersion != null) result.minClientVersion = minClientVersion;
    return result;
  }

  SkillManifestEntry._();

  factory SkillManifestEntry.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory SkillManifestEntry.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'SkillManifestEntry',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.external'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'id')
    ..aOS(2, _omitFieldNames ? '' : 'version')
    ..aOS(3, _omitFieldNames ? '' : 'manifestJson')
    ..aOS(4, _omitFieldNames ? '' : 'signature')
    ..aOB(5, _omitFieldNames ? '' : 'enabled')
    ..aOS(6, _omitFieldNames ? '' : 'minClientVersion')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  SkillManifestEntry clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  SkillManifestEntry copyWith(void Function(SkillManifestEntry) updates) =>
      super.copyWith((message) => updates(message as SkillManifestEntry))
          as SkillManifestEntry;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static SkillManifestEntry create() => SkillManifestEntry._();
  @$core.override
  SkillManifestEntry createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static SkillManifestEntry getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<SkillManifestEntry>(create);
  static SkillManifestEntry? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get id => $_getSZ(0);
  @$pb.TagNumber(1)
  set id($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasId() => $_has(0);
  @$pb.TagNumber(1)
  void clearId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get version => $_getSZ(1);
  @$pb.TagNumber(2)
  set version($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasVersion() => $_has(1);
  @$pb.TagNumber(2)
  void clearVersion() => $_clearField(2);

  /// manifest JSON 内容（完整，含 promptTemplate/schema/mode 等）
  @$pb.TagNumber(3)
  $core.String get manifestJson => $_getSZ(2);
  @$pb.TagNumber(3)
  set manifestJson($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasManifestJson() => $_has(2);
  @$pb.TagNumber(3)
  void clearManifestJson() => $_clearField(3);

  /// 服务端签名（base64；Phase B1 第二批生成）
  @$pb.TagNumber(4)
  $core.String get signature => $_getSZ(3);
  @$pb.TagNumber(4)
  set signature($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasSignature() => $_has(3);
  @$pb.TagNumber(4)
  void clearSignature() => $_clearField(4);

  /// 是否启用（false=客户端不应加载）
  @$pb.TagNumber(5)
  $core.bool get enabled => $_getBF(4);
  @$pb.TagNumber(5)
  set enabled($core.bool value) => $_setBool(4, value);
  @$pb.TagNumber(5)
  $core.bool hasEnabled() => $_has(4);
  @$pb.TagNumber(5)
  void clearEnabled() => $_clearField(5);

  /// 客户端最低版本要求（低于此版本客户端忽略）
  @$pb.TagNumber(6)
  $core.String get minClientVersion => $_getSZ(5);
  @$pb.TagNumber(6)
  set minClientVersion($core.String value) => $_setString(5, value);
  @$pb.TagNumber(6)
  $core.bool hasMinClientVersion() => $_has(5);
  @$pb.TagNumber(6)
  void clearMinClientVersion() => $_clearField(6);
}

const $core.bool _omitFieldNames =
    $core.bool.fromEnvironment('protobuf.omit_field_names');
const $core.bool _omitMessageNames =
    $core.bool.fromEnvironment('protobuf.omit_message_names');
