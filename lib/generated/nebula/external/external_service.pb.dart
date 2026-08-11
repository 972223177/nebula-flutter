// This is a generated file - do not edit.
//
// Generated from nebula/external/external_service.proto.

// @dart = 3.3

// ignore_for_file: annotate_overrides, camel_case_types, comment_references
// ignore_for_file: constant_identifier_names
// ignore_for_file: curly_braces_in_flow_control_structures
// ignore_for_file: deprecated_member_use_from_same_package, library_prefixes
// ignore_for_file: non_constant_identifier_names, prefer_relative_imports

import 'dart:core' as $core;

import 'package:fixnum/fixnum.dart' as $fixnum;
import 'package:protobuf/protobuf.dart' as $pb;

import 'external_service.pbenum.dart';

export 'package:protobuf/protobuf.dart' show GeneratedMessageGenericExtensions;

export 'external_service.pbenum.dart';

/// 天气查询响应。
class WeatherResponse extends $pb.GeneratedMessage {
  factory WeatherResponse({
    $core.String? formatted,
  }) {
    final result = create();
    if (formatted != null) result.formatted = formatted;
    return result;
  }

  WeatherResponse._();

  factory WeatherResponse.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory WeatherResponse.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'WeatherResponse',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.external'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'formatted')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  WeatherResponse clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  WeatherResponse copyWith(void Function(WeatherResponse) updates) =>
      super.copyWith((message) => updates(message as WeatherResponse))
          as WeatherResponse;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static WeatherResponse create() => WeatherResponse._();
  @$core.override
  WeatherResponse createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static WeatherResponse getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<WeatherResponse>(create);
  static WeatherResponse? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get formatted => $_getSZ(0);
  @$pb.TagNumber(1)
  set formatted($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasFormatted() => $_has(0);
  @$pb.TagNumber(1)
  void clearFormatted() => $_clearField(1);
}

/// 网页搜索请求。
class SearchRequest extends $pb.GeneratedMessage {
  factory SearchRequest({
    $core.String? query,
    $core.int? maxResults,
    $core.String? searchType,
  }) {
    final result = create();
    if (query != null) result.query = query;
    if (maxResults != null) result.maxResults = maxResults;
    if (searchType != null) result.searchType = searchType;
    return result;
  }

  SearchRequest._();

  factory SearchRequest.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory SearchRequest.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'SearchRequest',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.external'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'query')
    ..aI(2, _omitFieldNames ? '' : 'maxResults')
    ..aOS(3, _omitFieldNames ? '' : 'searchType')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  SearchRequest clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  SearchRequest copyWith(void Function(SearchRequest) updates) =>
      super.copyWith((message) => updates(message as SearchRequest))
          as SearchRequest;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static SearchRequest create() => SearchRequest._();
  @$core.override
  SearchRequest createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static SearchRequest getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<SearchRequest>(create);
  static SearchRequest? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get query => $_getSZ(0);
  @$pb.TagNumber(1)
  set query($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasQuery() => $_has(0);
  @$pb.TagNumber(1)
  void clearQuery() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.int get maxResults => $_getIZ(1);
  @$pb.TagNumber(2)
  set maxResults($core.int value) => $_setSignedInt32(1, value);
  @$pb.TagNumber(2)
  $core.bool hasMaxResults() => $_has(1);
  @$pb.TagNumber(2)
  void clearMaxResults() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get searchType => $_getSZ(2);
  @$pb.TagNumber(3)
  set searchType($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasSearchType() => $_has(2);
  @$pb.TagNumber(3)
  void clearSearchType() => $_clearField(3);
}

class SearchResultItem extends $pb.GeneratedMessage {
  factory SearchResultItem({
    $core.String? title,
    $core.String? snippet,
    $core.String? url,
  }) {
    final result = create();
    if (title != null) result.title = title;
    if (snippet != null) result.snippet = snippet;
    if (url != null) result.url = url;
    return result;
  }

  SearchResultItem._();

  factory SearchResultItem.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory SearchResultItem.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'SearchResultItem',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.external'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'title')
    ..aOS(2, _omitFieldNames ? '' : 'snippet')
    ..aOS(3, _omitFieldNames ? '' : 'url')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  SearchResultItem clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  SearchResultItem copyWith(void Function(SearchResultItem) updates) =>
      super.copyWith((message) => updates(message as SearchResultItem))
          as SearchResultItem;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static SearchResultItem create() => SearchResultItem._();
  @$core.override
  SearchResultItem createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static SearchResultItem getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<SearchResultItem>(create);
  static SearchResultItem? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get title => $_getSZ(0);
  @$pb.TagNumber(1)
  set title($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasTitle() => $_has(0);
  @$pb.TagNumber(1)
  void clearTitle() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get snippet => $_getSZ(1);
  @$pb.TagNumber(2)
  set snippet($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasSnippet() => $_has(1);
  @$pb.TagNumber(2)
  void clearSnippet() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get url => $_getSZ(2);
  @$pb.TagNumber(3)
  set url($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasUrl() => $_has(2);
  @$pb.TagNumber(3)
  void clearUrl() => $_clearField(3);
}

/// 网页搜索响应。
class SearchResponse extends $pb.GeneratedMessage {
  factory SearchResponse({
    $core.String? formatted,
    $core.Iterable<SearchResultItem>? items,
  }) {
    final result = create();
    if (formatted != null) result.formatted = formatted;
    if (items != null) result.items.addAll(items);
    return result;
  }

  SearchResponse._();

  factory SearchResponse.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory SearchResponse.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'SearchResponse',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.external'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'formatted')
    ..pPM<SearchResultItem>(2, _omitFieldNames ? '' : 'items',
        subBuilder: SearchResultItem.create)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  SearchResponse clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  SearchResponse copyWith(void Function(SearchResponse) updates) =>
      super.copyWith((message) => updates(message as SearchResponse))
          as SearchResponse;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static SearchResponse create() => SearchResponse._();
  @$core.override
  SearchResponse createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static SearchResponse getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<SearchResponse>(create);
  static SearchResponse? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get formatted => $_getSZ(0);
  @$pb.TagNumber(1)
  set formatted($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasFormatted() => $_has(0);
  @$pb.TagNumber(1)
  void clearFormatted() => $_clearField(1);

  @$pb.TagNumber(2)
  $pb.PbList<SearchResultItem> get items => $_getList(1);
}

/// IP 定位响应。
class IpLocationResponse extends $pb.GeneratedMessage {
  factory IpLocationResponse({
    $core.String? formatted,
    $core.String? country,
    $core.String? region,
    $core.String? city,
    $core.double? latitude,
    $core.double? longitude,
    $core.String? timezone,
    $core.String? isp,
  }) {
    final result = create();
    if (formatted != null) result.formatted = formatted;
    if (country != null) result.country = country;
    if (region != null) result.region = region;
    if (city != null) result.city = city;
    if (latitude != null) result.latitude = latitude;
    if (longitude != null) result.longitude = longitude;
    if (timezone != null) result.timezone = timezone;
    if (isp != null) result.isp = isp;
    return result;
  }

  IpLocationResponse._();

  factory IpLocationResponse.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory IpLocationResponse.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'IpLocationResponse',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.external'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'formatted')
    ..aOS(2, _omitFieldNames ? '' : 'country')
    ..aOS(3, _omitFieldNames ? '' : 'region')
    ..aOS(4, _omitFieldNames ? '' : 'city')
    ..aD(5, _omitFieldNames ? '' : 'latitude')
    ..aD(6, _omitFieldNames ? '' : 'longitude')
    ..aOS(7, _omitFieldNames ? '' : 'timezone')
    ..aOS(8, _omitFieldNames ? '' : 'isp')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  IpLocationResponse clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  IpLocationResponse copyWith(void Function(IpLocationResponse) updates) =>
      super.copyWith((message) => updates(message as IpLocationResponse))
          as IpLocationResponse;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static IpLocationResponse create() => IpLocationResponse._();
  @$core.override
  IpLocationResponse createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static IpLocationResponse getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<IpLocationResponse>(create);
  static IpLocationResponse? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get formatted => $_getSZ(0);
  @$pb.TagNumber(1)
  set formatted($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasFormatted() => $_has(0);
  @$pb.TagNumber(1)
  void clearFormatted() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get country => $_getSZ(1);
  @$pb.TagNumber(2)
  set country($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasCountry() => $_has(1);
  @$pb.TagNumber(2)
  void clearCountry() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get region => $_getSZ(2);
  @$pb.TagNumber(3)
  set region($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasRegion() => $_has(2);
  @$pb.TagNumber(3)
  void clearRegion() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.String get city => $_getSZ(3);
  @$pb.TagNumber(4)
  set city($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasCity() => $_has(3);
  @$pb.TagNumber(4)
  void clearCity() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.double get latitude => $_getN(4);
  @$pb.TagNumber(5)
  set latitude($core.double value) => $_setDouble(4, value);
  @$pb.TagNumber(5)
  $core.bool hasLatitude() => $_has(4);
  @$pb.TagNumber(5)
  void clearLatitude() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.double get longitude => $_getN(5);
  @$pb.TagNumber(6)
  set longitude($core.double value) => $_setDouble(5, value);
  @$pb.TagNumber(6)
  $core.bool hasLongitude() => $_has(5);
  @$pb.TagNumber(6)
  void clearLongitude() => $_clearField(6);

  @$pb.TagNumber(7)
  $core.String get timezone => $_getSZ(6);
  @$pb.TagNumber(7)
  set timezone($core.String value) => $_setString(6, value);
  @$pb.TagNumber(7)
  $core.bool hasTimezone() => $_has(6);
  @$pb.TagNumber(7)
  void clearTimezone() => $_clearField(7);

  @$pb.TagNumber(8)
  $core.String get isp => $_getSZ(7);
  @$pb.TagNumber(8)
  set isp($core.String value) => $_setString(7, value);
  @$pb.TagNumber(8)
  $core.bool hasIsp() => $_has(7);
  @$pb.TagNumber(8)
  void clearIsp() => $_clearField(8);
}

/// 单个可被 LLM 调用的工具定义，语义完全对齐 MCP Tool 规范。
/// MCP 字段映射：
///   MCP Tool.name         → Tool.name
///   MCP Tool.title        → Tool.title
///   MCP Tool.description  → Tool.description
///   MCP Tool.inputSchema  → Tool.inputSchema
///   MCP Tool.outputSchema → Tool.outputSchema
///   MCP Tool.annotations  → Tool.annotations
class Tool extends $pb.GeneratedMessage {
  factory Tool({
    $core.String? name,
    $core.String? title,
    $core.String? description,
    $core.String? category,
    $core.String? inputSchema,
    $core.String? outputSchema,
    RiskLevel? riskLevel,
    $core.String? version,
    $core.bool? requiresUserConsent,
    $core.String? displayName,
    $core.String? annotations,
  }) {
    final result = create();
    if (name != null) result.name = name;
    if (title != null) result.title = title;
    if (description != null) result.description = description;
    if (category != null) result.category = category;
    if (inputSchema != null) result.inputSchema = inputSchema;
    if (outputSchema != null) result.outputSchema = outputSchema;
    if (riskLevel != null) result.riskLevel = riskLevel;
    if (version != null) result.version = version;
    if (requiresUserConsent != null)
      result.requiresUserConsent = requiresUserConsent;
    if (displayName != null) result.displayName = displayName;
    if (annotations != null) result.annotations = annotations;
    return result;
  }

  Tool._();

  factory Tool.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory Tool.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'Tool',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.external'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'name')
    ..aOS(2, _omitFieldNames ? '' : 'title')
    ..aOS(3, _omitFieldNames ? '' : 'description')
    ..aOS(4, _omitFieldNames ? '' : 'category')
    ..aOS(5, _omitFieldNames ? '' : 'inputSchema')
    ..aOS(6, _omitFieldNames ? '' : 'outputSchema')
    ..aE<RiskLevel>(7, _omitFieldNames ? '' : 'riskLevel',
        enumValues: RiskLevel.values)
    ..aOS(8, _omitFieldNames ? '' : 'version')
    ..aOB(9, _omitFieldNames ? '' : 'requiresUserConsent')
    ..aOS(10, _omitFieldNames ? '' : 'displayName')
    ..aOS(11, _omitFieldNames ? '' : 'annotations')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Tool clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Tool copyWith(void Function(Tool) updates) =>
      super.copyWith((message) => updates(message as Tool)) as Tool;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static Tool create() => Tool._();
  @$core.override
  Tool createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static Tool getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<Tool>(create);
  static Tool? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get name => $_getSZ(0);
  @$pb.TagNumber(1)
  set name($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasName() => $_has(0);
  @$pb.TagNumber(1)
  void clearName() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get title => $_getSZ(1);
  @$pb.TagNumber(2)
  set title($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasTitle() => $_has(1);
  @$pb.TagNumber(2)
  void clearTitle() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get description => $_getSZ(2);
  @$pb.TagNumber(3)
  set description($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasDescription() => $_has(2);
  @$pb.TagNumber(3)
  void clearDescription() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.String get category => $_getSZ(3);
  @$pb.TagNumber(4)
  set category($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasCategory() => $_has(3);
  @$pb.TagNumber(4)
  void clearCategory() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.String get inputSchema => $_getSZ(4);
  @$pb.TagNumber(5)
  set inputSchema($core.String value) => $_setString(4, value);
  @$pb.TagNumber(5)
  $core.bool hasInputSchema() => $_has(4);
  @$pb.TagNumber(5)
  void clearInputSchema() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.String get outputSchema => $_getSZ(5);
  @$pb.TagNumber(6)
  set outputSchema($core.String value) => $_setString(5, value);
  @$pb.TagNumber(6)
  $core.bool hasOutputSchema() => $_has(5);
  @$pb.TagNumber(6)
  void clearOutputSchema() => $_clearField(6);

  @$pb.TagNumber(7)
  RiskLevel get riskLevel => $_getN(6);
  @$pb.TagNumber(7)
  set riskLevel(RiskLevel value) => $_setField(7, value);
  @$pb.TagNumber(7)
  $core.bool hasRiskLevel() => $_has(6);
  @$pb.TagNumber(7)
  void clearRiskLevel() => $_clearField(7);

  @$pb.TagNumber(8)
  $core.String get version => $_getSZ(7);
  @$pb.TagNumber(8)
  set version($core.String value) => $_setString(7, value);
  @$pb.TagNumber(8)
  $core.bool hasVersion() => $_has(7);
  @$pb.TagNumber(8)
  void clearVersion() => $_clearField(8);

  @$pb.TagNumber(9)
  $core.bool get requiresUserConsent => $_getBF(8);
  @$pb.TagNumber(9)
  set requiresUserConsent($core.bool value) => $_setBool(8, value);
  @$pb.TagNumber(9)
  $core.bool hasRequiresUserConsent() => $_has(8);
  @$pb.TagNumber(9)
  void clearRequiresUserConsent() => $_clearField(9);

  @$pb.TagNumber(10)
  $core.String get displayName => $_getSZ(9);
  @$pb.TagNumber(10)
  set displayName($core.String value) => $_setString(9, value);
  @$pb.TagNumber(10)
  $core.bool hasDisplayName() => $_has(9);
  @$pb.TagNumber(10)
  void clearDisplayName() => $_clearField(10);

  @$pb.TagNumber(11)
  $core.String get annotations => $_getSZ(10);
  @$pb.TagNumber(11)
  set annotations($core.String value) => $_setString(10, value);
  @$pb.TagNumber(11)
  $core.bool hasAnnotations() => $_has(10);
  @$pb.TagNumber(11)
  void clearAnnotations() => $_clearField(11);
}

/// external/tools/list 请求（MCP 对齐：tools/list）。
class ListToolsRequest extends $pb.GeneratedMessage {
  factory ListToolsRequest({
    $core.String? category,
    $core.bool? onlyAvailable,
    $core.Iterable<$core.String>? names,
    $core.String? searchKeyword,
  }) {
    final result = create();
    if (category != null) result.category = category;
    if (onlyAvailable != null) result.onlyAvailable = onlyAvailable;
    if (names != null) result.names.addAll(names);
    if (searchKeyword != null) result.searchKeyword = searchKeyword;
    return result;
  }

  ListToolsRequest._();

  factory ListToolsRequest.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory ListToolsRequest.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ListToolsRequest',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.external'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'category')
    ..aOB(2, _omitFieldNames ? '' : 'onlyAvailable')
    ..pPS(3, _omitFieldNames ? '' : 'names')
    ..aOS(4, _omitFieldNames ? '' : 'searchKeyword')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ListToolsRequest clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ListToolsRequest copyWith(void Function(ListToolsRequest) updates) =>
      super.copyWith((message) => updates(message as ListToolsRequest))
          as ListToolsRequest;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static ListToolsRequest create() => ListToolsRequest._();
  @$core.override
  ListToolsRequest createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static ListToolsRequest getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<ListToolsRequest>(create);
  static ListToolsRequest? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get category => $_getSZ(0);
  @$pb.TagNumber(1)
  set category($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasCategory() => $_has(0);
  @$pb.TagNumber(1)
  void clearCategory() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.bool get onlyAvailable => $_getBF(1);
  @$pb.TagNumber(2)
  set onlyAvailable($core.bool value) => $_setBool(1, value);
  @$pb.TagNumber(2)
  $core.bool hasOnlyAvailable() => $_has(1);
  @$pb.TagNumber(2)
  void clearOnlyAvailable() => $_clearField(2);

  @$pb.TagNumber(3)
  $pb.PbList<$core.String> get names => $_getList(2);

  @$pb.TagNumber(4)
  $core.String get searchKeyword => $_getSZ(3);
  @$pb.TagNumber(4)
  set searchKeyword($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasSearchKeyword() => $_has(3);
  @$pb.TagNumber(4)
  void clearSearchKeyword() => $_clearField(4);
}

/// external/tools/list 响应（MCP 对齐：tools/list result）。
class ListToolsResult extends $pb.GeneratedMessage {
  factory ListToolsResult({
    $core.Iterable<Tool>? tools,
    $fixnum.Int64? cacheTtlSeconds,
    $core.String? versionHash,
    $core.String? nextCursor,
  }) {
    final result = create();
    if (tools != null) result.tools.addAll(tools);
    if (cacheTtlSeconds != null) result.cacheTtlSeconds = cacheTtlSeconds;
    if (versionHash != null) result.versionHash = versionHash;
    if (nextCursor != null) result.nextCursor = nextCursor;
    return result;
  }

  ListToolsResult._();

  factory ListToolsResult.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory ListToolsResult.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ListToolsResult',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.external'),
      createEmptyInstance: create)
    ..pPM<Tool>(1, _omitFieldNames ? '' : 'tools', subBuilder: Tool.create)
    ..aInt64(2, _omitFieldNames ? '' : 'cacheTtlSeconds')
    ..aOS(3, _omitFieldNames ? '' : 'versionHash')
    ..aOS(4, _omitFieldNames ? '' : 'nextCursor')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ListToolsResult clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ListToolsResult copyWith(void Function(ListToolsResult) updates) =>
      super.copyWith((message) => updates(message as ListToolsResult))
          as ListToolsResult;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static ListToolsResult create() => ListToolsResult._();
  @$core.override
  ListToolsResult createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static ListToolsResult getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<ListToolsResult>(create);
  static ListToolsResult? _defaultInstance;

  @$pb.TagNumber(1)
  $pb.PbList<Tool> get tools => $_getList(0);

  @$pb.TagNumber(2)
  $fixnum.Int64 get cacheTtlSeconds => $_getI64(1);
  @$pb.TagNumber(2)
  set cacheTtlSeconds($fixnum.Int64 value) => $_setInt64(1, value);
  @$pb.TagNumber(2)
  $core.bool hasCacheTtlSeconds() => $_has(1);
  @$pb.TagNumber(2)
  void clearCacheTtlSeconds() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get versionHash => $_getSZ(2);
  @$pb.TagNumber(3)
  set versionHash($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasVersionHash() => $_has(2);
  @$pb.TagNumber(3)
  void clearVersionHash() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.String get nextCursor => $_getSZ(3);
  @$pb.TagNumber(4)
  set nextCursor($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasNextCursor() => $_has(3);
  @$pb.TagNumber(4)
  void clearNextCursor() => $_clearField(4);
}

/// external/tools/call 请求（MCP 对齐：tools/call）。
class CallToolRequest extends $pb.GeneratedMessage {
  factory CallToolRequest({
    $core.String? name,
    $core.String? arguments,
  }) {
    final result = create();
    if (name != null) result.name = name;
    if (arguments != null) result.arguments = arguments;
    return result;
  }

  CallToolRequest._();

  factory CallToolRequest.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory CallToolRequest.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'CallToolRequest',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.external'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'name')
    ..aOS(2, _omitFieldNames ? '' : 'arguments')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  CallToolRequest clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  CallToolRequest copyWith(void Function(CallToolRequest) updates) =>
      super.copyWith((message) => updates(message as CallToolRequest))
          as CallToolRequest;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static CallToolRequest create() => CallToolRequest._();
  @$core.override
  CallToolRequest createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static CallToolRequest getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<CallToolRequest>(create);
  static CallToolRequest? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get name => $_getSZ(0);
  @$pb.TagNumber(1)
  set name($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasName() => $_has(0);
  @$pb.TagNumber(1)
  void clearName() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get arguments => $_getSZ(1);
  @$pb.TagNumber(2)
  set arguments($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasArguments() => $_has(1);
  @$pb.TagNumber(2)
  void clearArguments() => $_clearField(2);
}

/// external/tools/call 响应，语义完全对齐 MCP CallToolResult。
class CallToolResult extends $pb.GeneratedMessage {
  factory CallToolResult({
    $core.String? resultJson,
    $core.Iterable<ParamIssue>? paramIssues,
    $core.bool? isError,
    $core.Iterable<Content>? content,
  }) {
    final result = create();
    if (resultJson != null) result.resultJson = resultJson;
    if (paramIssues != null) result.paramIssues.addAll(paramIssues);
    if (isError != null) result.isError = isError;
    if (content != null) result.content.addAll(content);
    return result;
  }

  CallToolResult._();

  factory CallToolResult.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory CallToolResult.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'CallToolResult',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.external'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'resultJson')
    ..pPM<ParamIssue>(2, _omitFieldNames ? '' : 'paramIssues',
        subBuilder: ParamIssue.create)
    ..aOB(3, _omitFieldNames ? '' : 'isError')
    ..pPM<Content>(4, _omitFieldNames ? '' : 'content',
        subBuilder: Content.create)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  CallToolResult clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  CallToolResult copyWith(void Function(CallToolResult) updates) =>
      super.copyWith((message) => updates(message as CallToolResult))
          as CallToolResult;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static CallToolResult create() => CallToolResult._();
  @$core.override
  CallToolResult createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static CallToolResult getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<CallToolResult>(create);
  static CallToolResult? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get resultJson => $_getSZ(0);
  @$pb.TagNumber(1)
  set resultJson($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasResultJson() => $_has(0);
  @$pb.TagNumber(1)
  void clearResultJson() => $_clearField(1);

  /// 参数约束未满足时的结构化提示（如缺必填/类型不符/空值）。
  /// 非空表示本次调用未真正执行外部上游，前端应据此引导用户补全参数，而非当作成功结果展示。
  @$pb.TagNumber(2)
  $pb.PbList<ParamIssue> get paramIssues => $_getList(1);

  @$pb.TagNumber(3)
  $core.bool get isError => $_getBF(2);
  @$pb.TagNumber(3)
  set isError($core.bool value) => $_setBool(2, value);
  @$pb.TagNumber(3)
  $core.bool hasIsError() => $_has(2);
  @$pb.TagNumber(3)
  void clearIsError() => $_clearField(3);

  /// true 时 content 中应包含错误描述，false 为正常执行结果
  @$pb.TagNumber(4)
  $pb.PbList<Content> get content => $_getList(3);
}

/// MCP 对齐：工具调用返回的单个内容块，支持 text / image（resource 预留）。
/// 对应 MCP TextContent / ImageContent，通过 type 字段区分。
class Content extends $pb.GeneratedMessage {
  factory Content({
    $core.String? type,
    $core.String? text,
    $core.List<$core.int>? data,
    $core.String? mimeType,
  }) {
    final result = create();
    if (type != null) result.type = type;
    if (text != null) result.text = text;
    if (data != null) result.data = data;
    if (mimeType != null) result.mimeType = mimeType;
    return result;
  }

  Content._();

  factory Content.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory Content.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'Content',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.external'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'type')
    ..aOS(2, _omitFieldNames ? '' : 'text')
    ..a<$core.List<$core.int>>(
        3, _omitFieldNames ? '' : 'data', $pb.PbFieldType.OY)
    ..aOS(4, _omitFieldNames ? '' : 'mimeType')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Content clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Content copyWith(void Function(Content) updates) =>
      super.copyWith((message) => updates(message as Content)) as Content;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static Content create() => Content._();
  @$core.override
  Content createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static Content getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<Content>(create);
  static Content? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get type => $_getSZ(0);
  @$pb.TagNumber(1)
  set type($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasType() => $_has(0);
  @$pb.TagNumber(1)
  void clearType() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get text => $_getSZ(1);
  @$pb.TagNumber(2)
  set text($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasText() => $_has(1);
  @$pb.TagNumber(2)
  void clearText() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.List<$core.int> get data => $_getN(2);
  @$pb.TagNumber(3)
  set data($core.List<$core.int> value) => $_setBytes(2, value);
  @$pb.TagNumber(3)
  $core.bool hasData() => $_has(2);
  @$pb.TagNumber(3)
  void clearData() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.String get mimeType => $_getSZ(3);
  @$pb.TagNumber(4)
  set mimeType($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasMimeType() => $_has(3);
  @$pb.TagNumber(4)
  void clearMimeType() => $_clearField(4);
}

/// 单个参数约束问题（缺参/类型错/空值等），供前端程序化识别并引导用户补全。
class ParamIssue extends $pb.GeneratedMessage {
  factory ParamIssue({
    $core.String? param,
    $core.String? reason,
    $core.String? hint,
  }) {
    final result = create();
    if (param != null) result.param = param;
    if (reason != null) result.reason = reason;
    if (hint != null) result.hint = hint;
    return result;
  }

  ParamIssue._();

  factory ParamIssue.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory ParamIssue.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ParamIssue',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.external'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'param')
    ..aOS(2, _omitFieldNames ? '' : 'reason')
    ..aOS(3, _omitFieldNames ? '' : 'hint')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ParamIssue clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ParamIssue copyWith(void Function(ParamIssue) updates) =>
      super.copyWith((message) => updates(message as ParamIssue)) as ParamIssue;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static ParamIssue create() => ParamIssue._();
  @$core.override
  ParamIssue createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static ParamIssue getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<ParamIssue>(create);
  static ParamIssue? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get param => $_getSZ(0);
  @$pb.TagNumber(1)
  set param($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasParam() => $_has(0);
  @$pb.TagNumber(1)
  void clearParam() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get reason => $_getSZ(1);
  @$pb.TagNumber(2)
  set reason($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasReason() => $_has(1);
  @$pb.TagNumber(2)
  void clearReason() => $_clearField(2);

  @$pb.TagNumber(3)
  $core.String get hint => $_getSZ(2);
  @$pb.TagNumber(3)
  set hint($core.String value) => $_setString(2, value);
  @$pb.TagNumber(3)
  $core.bool hasHint() => $_has(2);
  @$pb.TagNumber(3)
  void clearHint() => $_clearField(3);
}

const $core.bool _omitFieldNames =
    $core.bool.fromEnvironment('protobuf.omit_field_names');
const $core.bool _omitMessageNames =
    $core.bool.fromEnvironment('protobuf.omit_message_names');
