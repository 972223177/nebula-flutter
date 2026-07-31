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

/// external/query_weather 请求。
class WeatherRequest extends $pb.GeneratedMessage {
  factory WeatherRequest({
    $core.String? city,
  }) {
    final result = create();
    if (city != null) result.city = city;
    return result;
  }

  WeatherRequest._();

  factory WeatherRequest.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory WeatherRequest.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'WeatherRequest',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.external'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'city')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  WeatherRequest clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  WeatherRequest copyWith(void Function(WeatherRequest) updates) =>
      super.copyWith((message) => updates(message as WeatherRequest))
          as WeatherRequest;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static WeatherRequest create() => WeatherRequest._();
  @$core.override
  WeatherRequest createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static WeatherRequest getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<WeatherRequest>(create);
  static WeatherRequest? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get city => $_getSZ(0);
  @$pb.TagNumber(1)
  set city($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasCity() => $_has(0);
  @$pb.TagNumber(1)
  void clearCity() => $_clearField(1);
}

/// external/query_weather 响应。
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

/// external/web_search 请求。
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

/// external/web_search 响应。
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

/// external/geo_ip 请求。
/// 此接口响应不包含业务参数（无 params 字段），仅通过 Response.code 和 Response.msg 表示操作结果。
/// IP 由服务端从连接元数据（x-client-ip / x-forwarded-for）提取客户端真实 IP，客户端无需传参。
class IpLocationRequest extends $pb.GeneratedMessage {
  factory IpLocationRequest() => create();

  IpLocationRequest._();

  factory IpLocationRequest.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory IpLocationRequest.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'IpLocationRequest',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.external'),
      createEmptyInstance: create)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  IpLocationRequest clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  IpLocationRequest copyWith(void Function(IpLocationRequest) updates) =>
      super.copyWith((message) => updates(message as IpLocationRequest))
          as IpLocationRequest;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static IpLocationRequest create() => IpLocationRequest._();
  @$core.override
  IpLocationRequest createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static IpLocationRequest getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<IpLocationRequest>(create);
  static IpLocationRequest? _defaultInstance;
}

/// external/geo_ip 响应。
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

/// 单个可被 LLM 调用的外部服务描述（工具定义）。
class ServiceDescriptor extends $pb.GeneratedMessage {
  factory ServiceDescriptor({
    $core.String? id,
    $core.String? name,
    $core.String? description,
    $core.String? category,
    $core.String? inputSchemaJson,
    $core.String? outputSchemaJson,
    RiskLevel? riskLevel,
    $core.String? version,
    $core.bool? requiresUserConsent,
  }) {
    final result = create();
    if (id != null) result.id = id;
    if (name != null) result.name = name;
    if (description != null) result.description = description;
    if (category != null) result.category = category;
    if (inputSchemaJson != null) result.inputSchemaJson = inputSchemaJson;
    if (outputSchemaJson != null) result.outputSchemaJson = outputSchemaJson;
    if (riskLevel != null) result.riskLevel = riskLevel;
    if (version != null) result.version = version;
    if (requiresUserConsent != null)
      result.requiresUserConsent = requiresUserConsent;
    return result;
  }

  ServiceDescriptor._();

  factory ServiceDescriptor.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory ServiceDescriptor.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ServiceDescriptor',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.external'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'id')
    ..aOS(2, _omitFieldNames ? '' : 'name')
    ..aOS(3, _omitFieldNames ? '' : 'description')
    ..aOS(4, _omitFieldNames ? '' : 'category')
    ..aOS(5, _omitFieldNames ? '' : 'inputSchemaJson')
    ..aOS(6, _omitFieldNames ? '' : 'outputSchemaJson')
    ..aE<RiskLevel>(7, _omitFieldNames ? '' : 'riskLevel',
        enumValues: RiskLevel.values)
    ..aOS(8, _omitFieldNames ? '' : 'version')
    ..aOB(9, _omitFieldNames ? '' : 'requiresUserConsent')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ServiceDescriptor clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ServiceDescriptor copyWith(void Function(ServiceDescriptor) updates) =>
      super.copyWith((message) => updates(message as ServiceDescriptor))
          as ServiceDescriptor;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static ServiceDescriptor create() => ServiceDescriptor._();
  @$core.override
  ServiceDescriptor createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static ServiceDescriptor getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<ServiceDescriptor>(create);
  static ServiceDescriptor? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get id => $_getSZ(0);
  @$pb.TagNumber(1)
  set id($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasId() => $_has(0);
  @$pb.TagNumber(1)
  void clearId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get name => $_getSZ(1);
  @$pb.TagNumber(2)
  set name($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasName() => $_has(1);
  @$pb.TagNumber(2)
  void clearName() => $_clearField(2);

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
  $core.String get inputSchemaJson => $_getSZ(4);
  @$pb.TagNumber(5)
  set inputSchemaJson($core.String value) => $_setString(4, value);
  @$pb.TagNumber(5)
  $core.bool hasInputSchemaJson() => $_has(4);
  @$pb.TagNumber(5)
  void clearInputSchemaJson() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.String get outputSchemaJson => $_getSZ(5);
  @$pb.TagNumber(6)
  set outputSchemaJson($core.String value) => $_setString(5, value);
  @$pb.TagNumber(6)
  $core.bool hasOutputSchemaJson() => $_has(5);
  @$pb.TagNumber(6)
  void clearOutputSchemaJson() => $_clearField(6);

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
}

/// external/list_services 请求。
class ListServicesRequest extends $pb.GeneratedMessage {
  factory ListServicesRequest({
    $core.String? category,
    $core.bool? onlyAvailable,
    $core.Iterable<$core.String>? ids,
    $core.String? searchKeyword,
  }) {
    final result = create();
    if (category != null) result.category = category;
    if (onlyAvailable != null) result.onlyAvailable = onlyAvailable;
    if (ids != null) result.ids.addAll(ids);
    if (searchKeyword != null) result.searchKeyword = searchKeyword;
    return result;
  }

  ListServicesRequest._();

  factory ListServicesRequest.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory ListServicesRequest.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ListServicesRequest',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.external'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'category')
    ..aOB(2, _omitFieldNames ? '' : 'onlyAvailable')
    ..pPS(3, _omitFieldNames ? '' : 'ids')
    ..aOS(4, _omitFieldNames ? '' : 'searchKeyword')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ListServicesRequest clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ListServicesRequest copyWith(void Function(ListServicesRequest) updates) =>
      super.copyWith((message) => updates(message as ListServicesRequest))
          as ListServicesRequest;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static ListServicesRequest create() => ListServicesRequest._();
  @$core.override
  ListServicesRequest createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static ListServicesRequest getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<ListServicesRequest>(create);
  static ListServicesRequest? _defaultInstance;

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
  $pb.PbList<$core.String> get ids => $_getList(2);

  @$pb.TagNumber(4)
  $core.String get searchKeyword => $_getSZ(3);
  @$pb.TagNumber(4)
  set searchKeyword($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasSearchKeyword() => $_has(3);
  @$pb.TagNumber(4)
  void clearSearchKeyword() => $_clearField(4);
}

/// external/list_services 响应。
class ListServicesResponse extends $pb.GeneratedMessage {
  factory ListServicesResponse({
    $core.Iterable<ServiceDescriptor>? services,
    $fixnum.Int64? cacheTtlSeconds,
    $core.String? versionHash,
  }) {
    final result = create();
    if (services != null) result.services.addAll(services);
    if (cacheTtlSeconds != null) result.cacheTtlSeconds = cacheTtlSeconds;
    if (versionHash != null) result.versionHash = versionHash;
    return result;
  }

  ListServicesResponse._();

  factory ListServicesResponse.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory ListServicesResponse.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'ListServicesResponse',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.external'),
      createEmptyInstance: create)
    ..pPM<ServiceDescriptor>(1, _omitFieldNames ? '' : 'services',
        subBuilder: ServiceDescriptor.create)
    ..aInt64(2, _omitFieldNames ? '' : 'cacheTtlSeconds')
    ..aOS(3, _omitFieldNames ? '' : 'versionHash')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ListServicesResponse clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ListServicesResponse copyWith(void Function(ListServicesResponse) updates) =>
      super.copyWith((message) => updates(message as ListServicesResponse))
          as ListServicesResponse;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static ListServicesResponse create() => ListServicesResponse._();
  @$core.override
  ListServicesResponse createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static ListServicesResponse getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<ListServicesResponse>(create);
  static ListServicesResponse? _defaultInstance;

  @$pb.TagNumber(1)
  $pb.PbList<ServiceDescriptor> get services => $_getList(0);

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
}

/// external/call_service 请求。
class CallServiceRequest extends $pb.GeneratedMessage {
  factory CallServiceRequest({
    $core.String? serviceId,
    $core.String? paramsJson,
  }) {
    final result = create();
    if (serviceId != null) result.serviceId = serviceId;
    if (paramsJson != null) result.paramsJson = paramsJson;
    return result;
  }

  CallServiceRequest._();

  factory CallServiceRequest.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory CallServiceRequest.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'CallServiceRequest',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.external'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'serviceId')
    ..aOS(2, _omitFieldNames ? '' : 'paramsJson')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  CallServiceRequest clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  CallServiceRequest copyWith(void Function(CallServiceRequest) updates) =>
      super.copyWith((message) => updates(message as CallServiceRequest))
          as CallServiceRequest;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static CallServiceRequest create() => CallServiceRequest._();
  @$core.override
  CallServiceRequest createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static CallServiceRequest getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<CallServiceRequest>(create);
  static CallServiceRequest? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get serviceId => $_getSZ(0);
  @$pb.TagNumber(1)
  set serviceId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasServiceId() => $_has(0);
  @$pb.TagNumber(1)
  void clearServiceId() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.String get paramsJson => $_getSZ(1);
  @$pb.TagNumber(2)
  set paramsJson($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasParamsJson() => $_has(1);
  @$pb.TagNumber(2)
  void clearParamsJson() => $_clearField(2);
}

/// external/call_service 响应。
class CallServiceResponse extends $pb.GeneratedMessage {
  factory CallServiceResponse({
    $core.String? resultJson,
  }) {
    final result = create();
    if (resultJson != null) result.resultJson = resultJson;
    return result;
  }

  CallServiceResponse._();

  factory CallServiceResponse.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromBuffer(data, registry);
  factory CallServiceResponse.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      create()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'CallServiceResponse',
      package: const $pb.PackageName(
          _omitMessageNames ? '' : 'com.nebula.chat.external'),
      createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'resultJson')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  CallServiceResponse clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  CallServiceResponse copyWith(void Function(CallServiceResponse) updates) =>
      super.copyWith((message) => updates(message as CallServiceResponse))
          as CallServiceResponse;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static CallServiceResponse create() => CallServiceResponse._();
  @$core.override
  CallServiceResponse createEmptyInstance() => create();
  @$core.pragma('dart2js:noInline')
  static CallServiceResponse getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<CallServiceResponse>(create);
  static CallServiceResponse? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get resultJson => $_getSZ(0);
  @$pb.TagNumber(1)
  set resultJson($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasResultJson() => $_has(0);
  @$pb.TagNumber(1)
  void clearResultJson() => $_clearField(1);
}

const $core.bool _omitFieldNames =
    $core.bool.fromEnvironment('protobuf.omit_field_names');
const $core.bool _omitMessageNames =
    $core.bool.fromEnvironment('protobuf.omit_message_names');
