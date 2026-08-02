import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nebula_flutter/core/constants/api_methods.dart';
import 'package:nebula_flutter/core/error/app_exceptions.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec_provider.dart';
import 'package:nebula_flutter/generated/nebula/external/external_service.pb.dart';

/// 外部服务（天气 / 网页搜索 / 服务发现与通用调用）Repository。
///
/// 所有对外部 API 的调用均通过服务端 gRPC 代理，客户端不持有 API Key，
/// 配额管理也由服务端统一处理。响应错误码映射：
/// - 1600 QUOTA_EXCEEDED：免费配额已用完
/// - 1601 SERVICE_UNAVAILABLE：服务暂时不可用
/// - 1602 INVALID_CITY：城市不存在
/// - 1004 RATE_LIMITED：请求过于频繁
///
/// 天气 / 搜索为具体服务代理（返回格式化文本，失败按调用方约定返回 null/空串）；
/// 服务发现（list_services / call_service）为 LLM Agent Function Calling 支撑，
/// 异常透传（不 try-catch），由调用方（agent）处理 [AppException]：
/// - 未知 service_id → NOT_FOUND(1003)
/// - params_json 非法（非 JSON / 非对象 / 缺必填 / 类型不符）→ INVALID_PARAM(1000)
/// 外部服务网关抽象（可测性接缝）。
///
/// 与 [LlmModelController] 同模式：具体 [ExternalQueryRepository] 实现本接口，
/// 上层（[AssistantService]）只依赖抽象，测试可用 Fake 返回可控结果而无需
/// 构造 GrpcCodec / 发起真实请求。
abstract class ExternalServiceGateway {
  /// 查询天气，成功返回格式化天气文本，失败返回 null。
  Future<String?> queryWeather(String city);

  /// 网页搜索，成功返回格式化搜索结果文本，失败返回 null。
  Future<String?> webSearch(String query);
}

/// 外部查询 Repository：天气 / 搜索 legacy 容错 + strict callService / listServices。
///
/// **迁移自** `lib/features/ai_assistant/data/services/external_service_repository.dart`
/// （迁移不重写 D-01）：保留 legacy 容错方法 [queryWeather] / [webSearch] 的
/// try-catch 返回 null/'' 不动（[ExternalServiceTool] 依赖 null/''，D-02）；
/// [callService] / [listServices] 为 strict 路径（不 try-catch，[AppException]
/// 原样上抛，错误传播铁律）。
class ExternalQueryRepository implements ExternalServiceGateway {
  final GrpcCodec _codec;

  ExternalQueryRepository(this._codec);

  /// 查询天气，成功返回格式化天气文本，失败返回 null。
  @override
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
  @override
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

  /// 服务发现：拉取当前可用外部服务清单（LLM Agent 工具目录）。
  ///
  /// 返回 [ListServicesResponse]，含 [ServiceDescriptor] 列表、客户端缓存建议
  /// TTL（秒）、完整内容哈希（任一字段变化即变，客户端据此判断是否重拉）。
  ///
  /// [category] 按分类过滤（空表示不过滤）；[onlyAvailable] 仅返回可用服务
  /// （当前所有服务视为可用，字段保留待实时探测）；[ids] 按 id 精确拉取
  /// （空表示全部）；[searchKeyword] 按 name/description 模糊过滤（空表示不过滤）。
  ///
  /// 失败抛 [AppException]，由调用方处理（如重试 / 提示）。
  Future<ListServicesResponse> listServices({
    String? category,
    bool onlyAvailable = false,
    List<String>? ids,
    String? searchKeyword,
  }) {
    final req = ListServicesRequest(
      category: category,
      onlyAvailable: onlyAvailable,
      ids: ids,
      searchKeyword: searchKeyword,
    );
    return _codec.sendRequest<ListServicesRequest, ListServicesResponse>(
      method: ApiMethods.externalListServices,
      request: req,
      fromBuffer: ListServicesResponse.fromBuffer,
    );
  }

  /// 调用指定外部服务（通用 Agent 工具执行入口）。
  ///
  /// [serviceId] 为目标服务 id（等于 [ServiceDescriptor.id），[paramsJson]
  /// 须符合该服务 input_schema_json。返回 result_json 字符串（须符合
  /// 该服务 output_schema_json）。
  ///
  /// 失败抛 [AppException]：未知 service_id → NOT_FOUND(1003)；
  /// params_json 非法 → INVALID_PARAM(1000)；上游配额/不可用/限流 →
  /// 复用 SERVICE_UNAVAILABLE / QUOTA_EXCEEDED / RATE_LIMITED。
  Future<String> callService(String serviceId, String paramsJson) {
    final req = CallServiceRequest(serviceId: serviceId, paramsJson: paramsJson);
    return _codec
        .sendRequest<CallServiceRequest, CallServiceResponse>(
          method: ApiMethods.externalCallService,
          request: req,
          fromBuffer: CallServiceResponse.fromBuffer,
        )
        .then((resp) => resp.resultJson);
  }
}

/// 外部服务仓库 Provider（依赖 [grpcCodecProvider]）。
///
/// [AIAssistantNotifier] 经此获取 [ExternalServiceGateway] 注入 [AssistantService]，
/// 用于 AI 助手的天气 / 搜索等 Agent 工具调用。测试可 override 为 Fake 实现，
/// 避免构造 [GrpcCodec] / 发起真实请求。
final externalServiceRepositoryProvider = Provider<ExternalServiceGateway>(
  (ref) => ExternalQueryRepository(ref.watch(grpcCodecProvider)),
);
