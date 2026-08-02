/// ExternalQueryProvider 注册表（EXTERNAL-07 / D-08 隐私模式）。
///
/// 进程启动经 [registerDefault] 注册 NebulaExternalQueryProvider（唯一默认）。
/// **无 custom 集合**（D-08：custom 不注册，customDirect 模式仅预留枚举位）。
/// 镜像 [CloudProviderRegistry] 骨架（final class + 幂等注册）。
library;

import 'package:nebula_flutter/core/services/llm/external/external_query_provider.dart';

/// ExternalQueryProvider 注册表。
final class ExternalQueryProviderRegistry {
  final List<ExternalQueryProvider> _builtins = [];
  bool _registered = false;

  ExternalQueryProviderRegistry();

  /// 注册默认 Provider（唯一：NebulaExternalQueryProvider）。
  ///
  /// 幂等：多次调用不重复注册。若 [nebula] 已注册则跳过（镜像
  /// [CloudProviderRegistry.registerBuiltins] 的 `_builtinsRegistered` flag +
  /// `any` 防重模式）。
  void registerDefault(ExternalQueryProvider nebula) {
    if (_registered) return;
    if (!_builtins.any((p) => p.id == 'nebula')) {
      _builtins.add(nebula);
    }
    _registered = true;
  }

  /// 按 id 取 Provider；不存在返回 null。
  ExternalQueryProvider? get(String id) {
    for (final p in _builtins) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// 全部 Provider（仅默认 nebula）。
  List<ExternalQueryProvider> list() => List.unmodifiable(_builtins);

  /// 是否包含指定 id 的 Provider。
  bool contains(String id) => get(id) != null;
}
