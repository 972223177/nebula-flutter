/// ExternalQueryRouter：按 serviceId/category 路由到 Provider（EXTERNAL-01）。
///
/// 轻量转发层，纯 Dart 无网络/缓存逻辑。构造注入 [ExternalQueryProviderRegistry]，
/// 遍历注册表 Provider 按 category 过滤后返回匹配 Provider。
/// 本 phase 仅 nebula 单一 Provider，直接返回；为后续多 Provider 预留。
library;

import 'package:nebula_flutter/core/services/llm/external/external_query_provider.dart';
import 'package:nebula_flutter/core/services/llm/external/external_query_registry.dart';

/// 外部查询路由：将 serviceId/category 解析为具体 Provider。
class ExternalQueryRouter {
  final ExternalQueryProviderRegistry _registry;

  ExternalQueryRouter(this._registry);

  /// 按 [serviceId]（可选 [category]）解析 Provider。
  ///
  /// [category] 非空时过滤 `p.category == category`；命中即返回该 Provider。
  /// 无匹配返回 null。
  ExternalQueryProvider? providerFor(String serviceId, {String? category}) {
    final providers = _registry.list();
    for (final p in providers) {
      if (category != null && p.category != category) continue;
      return p;
    }
    return null;
  }
}
