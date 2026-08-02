/// NebulaExternalQueryProvider：唯一默认外部查询 Provider（EXTERNAL-03 / D-04）。
///
/// 走统一 `external/call_service`（[ApiMethods.externalCallService]），
/// 不经 direct `external/web_search` / `external/query_weather`（D-04）。
/// 客户端零 API Key，所有调用经 nebula_server 后端转发。
///
/// [query] 为 strict 路径（不 try-catch，[AppException] 原样上抛），
/// [healthCheck] 经 [ExternalQueryRepository.listServices] 探测。
library;

import 'dart:convert';

import 'package:nebula_flutter/core/error/app_exceptions.dart';
import 'package:nebula_flutter/core/services/llm/external/external_query_provider.dart';
import 'package:nebula_flutter/core/services/llm/external/external_query_repository.dart';

/// Nebula 后端转发 Provider（唯一默认，D-08）。
class NebulaExternalQueryProvider implements ExternalQueryProvider {
  final ExternalQueryRepository _repo;

  NebulaExternalQueryProvider(this._repo);

  @override
  String get id => 'nebula';

  @override
  String get name => 'Nebula';

  @override
  String get category => 'external';

  @override
  ExternalQueryMode get mode => ExternalQueryMode.nebula;

  /// 执行外部查询：经 [ExternalQueryRepository.callService] 调用服务端，
  /// 解析 result_json 为 [ExternalQueryResult]。
  ///
  /// **strict 路径不 try-catch**，[AppException] 原样上抛（错误传播铁律）。
  @override
  Future<ExternalQueryResult> query(String serviceId, Map<String, dynamic> params) async {
    final resultJson = await _repo.callService(serviceId, jsonEncode(params));
    return ExternalQueryResult.fromResultJson(serviceId, resultJson);
  }

  /// 健康检查：经 [ExternalQueryRepository.listServices] 探测服务可用性。
  ///
  /// 成功返回 [TestResult.ok]；抛 [AppException] 返回 [TestResult.error]。
  @override
  Future<TestResult> healthCheck() async {
    final sw = Stopwatch()..start();
    try {
      await _repo.listServices(ids: ['web_search', 'weather']);
      sw.stop();
      return TestResult(ok: true, latency: sw.elapsed);
    } on AppException catch (e) {
      sw.stop();
      return TestResult(ok: false, latency: sw.elapsed, error: e.message);
    }
  }
}
