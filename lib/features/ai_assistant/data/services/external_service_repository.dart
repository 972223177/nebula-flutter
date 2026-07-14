import 'package:nebula_flutter/core/constants/api_methods.dart';
import 'package:nebula_flutter/core/error/app_exceptions.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec.dart';
import 'package:nebula_flutter/generated/nebula/external/external_service.pb.dart';

/// 外部服务（天气 / 网页搜索）Repository。
///
/// 所有对外部 API 的调用均通过服务端 gRPC 代理，客户端不持有 API Key，
/// 配额管理也由服务端统一处理。响应错误码映射：
/// - 1600 QUOTA_EXCEEDED：免费配额已用完
/// - 1601 SERVICE_UNAVAILABLE：服务暂时不可用
/// - 1602 INVALID_CITY：城市不存在
/// - 1004 RATE_LIMITED：请求过于频繁
class ExternalServiceRepository {
  final GrpcCodec _codec;

  ExternalServiceRepository(this._codec);

  /// 查询天气，成功返回格式化天气文本，失败返回 null。
  Future<String?> queryWeather(String city) async {
    try {
      final req = WeatherRequest(city: city);
      final resp = await _codec.sendRequest<WeatherRequest, WeatherResponse>(
        method: ApiMethods.externalQueryWeather,
        request: req,
        fromBuffer: WeatherResponse.fromBuffer,
      );
      return resp.formatted;
    } on AppException {
      return null;
    }
  }

  /// 网页搜索，成功返回格式化搜索结果文本，失败返回 null。
  /// 配额耗尽时返回空字符串（由调用方判断显示配额提示）。
  ///
  /// [searchType] 搜索类型：'search'（默认网页）、'news'（新闻）等，
  /// 服务端白名单校验，非法值回退 search。
  Future<String?> webSearch(String query, {int maxResults = 5, String searchType = 'search'}) async {
    try {
      final req = SearchRequest(
        query: query,
        maxResults: maxResults,
        searchType: searchType,
      );
      final resp = await _codec.sendRequest<SearchRequest, SearchResponse>(
        method: ApiMethods.externalWebSearch,
        request: req,
        fromBuffer: SearchResponse.fromBuffer,
      );
      return resp.formatted;
    } on AppException catch (e) {
      // 1600 = QUOTA_EXCEEDED，返回空串让调用方显示提示
      if (e.code == 1600) return '';
      return null;
    }
  }
}
