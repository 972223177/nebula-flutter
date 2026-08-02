/// ExternalQueryProvider 抽象与数据契约（EXTERNAL-01 / D-08）。
///
/// 外部查询 Provider 的统一契约：`id` / `name` / `category` / `mode` 元数据 +
/// `query` / `healthCheck` 两个能力方法。业务层（[WebSearchSkill] /
/// [WeatherSkill]）经 [query] 统一入口触发外部查询，**客户端零 API Key**，
/// 所有调用经 Nebula 后端转发。
///
/// 本文件为纯 Dart，**不 import package:flutter**（[ExternalQueryMode] /
/// [ExternalQueryResult] / [TestResult] 为轻量值对象）。
library;

import 'dart:convert';

/// 外部查询 Provider 类型（D-08 隐私模式预留）。
enum ExternalQueryMode {
  /// Nebula 后端转发（客户端零 key，唯一默认）。
  nebula,

  /// 自定义端点直连（预留，本 phase 不实现）。
  customDirect,
}

/// 外部查询结果：服务端权威 `formatted` 文本 + 结构化 `items`（D-03）。
///
/// [formatted] 为服务端权威净化文本，直接注入 LLM context（WebSearchSkill /
/// WeatherSkill 的 SkillSuccess.value['formatted']）；[items] 为结构化条目
/// （web_search 有 title/snippet/url；weather 无 items，为空列表）。
class ExternalQueryResult {
  /// 服务端权威格式化文本（净化由服务端 Invoker 负责）。
  final String formatted;

  /// 结构化条目列表（web_search 有，weather 为空）。
  final List<Map<String, dynamic>> items;

  const ExternalQueryResult({
    required this.formatted,
    this.items = const [],
  });

  /// 解析服务端 result_json 为 [ExternalQueryResult]。
  ///
  /// 用 `dart:convert` 的 [jsonDecode]（**非 SchemaParser**，Pitfall 3）解析；
  /// 仅当 `decoded['items'] is List` 时遍历提取 `{title, snippet, url}`
  /// （web_search 有 items；weather 无 items，容忍缺失，Pitfall 2）；
  /// `formatted` 缺失回退空串。
  factory ExternalQueryResult.fromResultJson(String serviceId, String resultJson) {
    Map<String, dynamic> decoded;
    try {
      final parsed = jsonDecode(resultJson);
      decoded = parsed is Map<String, dynamic> ? parsed : <String, dynamic>{};
    } on FormatException {
      decoded = <String, dynamic>{};
    }

    final items = <Map<String, dynamic>>[];
    final rawItems = decoded['items'];
    if (rawItems is List) {
      for (final item in rawItems) {
        if (item is! Map<String, dynamic>) continue;
        items.add({
          'title': item['title'],
          'snippet': item['snippet'],
          'url': item['url'],
        });
      }
    }

    return ExternalQueryResult(
      formatted: decoded['formatted'] as String? ?? '',
      items: items,
    );
  }
}

/// 测试连接结果（≤1 秒返回成功/失败 + 延迟）。
///
/// 镜像 [CloudProvider.TestResult]（cloud_provider.dart:125-135）。
class TestResult {
  final bool ok;
  final Duration latency;
  final String? error;

  const TestResult({
    required this.ok,
    required this.latency,
    this.error,
  });
}

/// 外部查询 Provider 抽象。
abstract class ExternalQueryProvider {
  /// 唯一标识（本 phase 仅 'nebula'）。
  String get id;

  /// 展示名（'Nebula'）。
  String get name;

  /// 服务分类（本 phase 为 'external'）。
  String get category;

  /// Provider 模式（[ExternalQueryMode.nebula] / customDirect 预留）。
  ExternalQueryMode get mode;

  /// 执行外部查询。
  ///
  /// [serviceId] 为目标服务 id（如 'web_search' / 'weather'）；
  /// [params] 为服务入参（符合该服务 input_schema）。
  /// 返回 [ExternalQueryResult]（formatted + items）。
  Future<ExternalQueryResult> query(String serviceId, Map<String, dynamic> params);

  /// 健康检查：探测服务可用性。
  Future<TestResult> healthCheck();
}
