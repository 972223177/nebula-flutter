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
  /// [category] 非空时过滤 `p.category == category`。
  /// 命中首个 category 匹配的 Provider 即返回。
  ///
  /// IN-03 语义：当前 Provider 抽象（[ExternalQueryProvider]）是**通用转发**（如
  /// nebula provider 本身支持所有已注册服务），无 `supportsService` 能力位，因此
  /// [serviceId] 不参与"provider 选择"，而是作为入参透传给所选 provider 的
  /// [ExternalQueryProvider.query]。当未来引入多 Provider（customDirect）时，
  /// 在此处补充 `supportsService` 能力位即可，serviceId 路由逻辑收敛于此。
  ///
  /// 无匹配返回 null（调用方应回退到默认 Provider 或报错）。
  ExternalQueryProvider? providerFor(String serviceId, {String? category}) {
    final providers = _registry.list();
    for (final p in providers) {
      if (category != null && p.category != category) continue;
      return p;
    }
    return null;
  }
}
