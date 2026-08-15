/// Cloud Provider 注册表（CLOUD-04 / C2 确定性）。
///
/// 进程启动经 [registerBuiltins] 注册 Anthropic 内置 Provider（OpenAI 内置已删，
/// 其 chat/completions 形态由 [CustomEndpointProvider] 覆盖），
/// **不注册** [CustomEndpointProvider]（C2：Custom 默认不注册，用户须经
/// [addCustom] 显式添加后才进入运行集合）。builtin 不可删除仅可编辑。
library;

import 'package:nebula_flutter/core/services/llm/provider/anthropic_provider.dart';
import 'package:nebula_flutter/core/services/llm/provider/cloud_provider.dart';
import 'package:nebula_flutter/core/services/llm/provider/custom_endpoint_provider.dart';

/// Cloud Provider 注册表。
final class CloudProviderRegistry {
  final List<CloudProvider> _builtins;
  final List<CloudProvider> _custom = [];

  /// 已被用户删除的内置 Provider id（持久化恢复，重启后不再注册/展示）。
  ///
  /// 内置 Provider 本不可删除（启动经 [registerBuiltins] 注册），为支持「内置
  /// 可删除」引入此集合：用户删除某内置后记录其 id，[remove] 从 `_builtins` 移除，
  /// 重启经 [restoreDeletedBuiltins] 恢复此集合时再次从 `_builtins` 移除，实现
  /// 持久化删除（而非仅运行期隐藏）。
  final Set<String> _deletedBuiltinIds = {};

  /// custom Provider 的配置元数据（id → config），供 `testConnection` /
  /// `createRuntime` 读取 endpoint / modelName（Key 不在其中）。
  final Map<String, ProviderConfig> _configs = {};
  bool _builtinsRegistered = false;

  CloudProviderRegistry({List<CloudProvider>? builtins})
      : _builtins = builtins ?? <CloudProvider>[] {
    registerBuiltins();
  }

  /// 注册内置 Provider（Anthropic，**不注册** Custom / OpenAI——C2 确定性）。
  ///
  /// OpenAI 内置已删：其 chat/completions 形态由 [CustomEndpointProvider]
  /// 100% 覆盖（[CustomRuntime] 即 OpenAI-compatible 实现），保留 OpenAiProvider
  /// 属重复死代码。Anthropic 保留（协议不兼容 chat/completions，VPN 直连 Claude
  /// 需其独立 `/messages` 实现），但不预置 Key，用户经协议下拉手动配置。
  ///
  /// 幂等：多次调用不重复注册。若 [builtins] 注入已含同 id Provider 则跳过
  /// 重复注册（测试可用 Fake Provider 覆盖内置实现，避免真实网络）。
  void registerBuiltins() {
    if (_builtinsRegistered) return;
    if (!_builtins.any((p) => p.id == 'anthropic')) {
      _builtins.add(const AnthropicProvider());
    }
    _builtinsRegistered = true;
  }

  /// 用户显式添加 Custom Provider（默认-off 的显式入口）。
  void addCustom(ProviderConfig config) {
    if (_custom.any((p) => p.id == config.providerId)) return;
    _custom.add(CustomEndpointProvider(null, config.providerId));
    _configs[config.providerId] = config; // 保留 endpoint/model 元数据（非 Key）。
  }

  /// 更新已存在 Provider（builtin 或 custom）的配置元数据（endpoint/model）。
  ///
  /// WR-02：builtin Provider 编辑 endpoint/model 时不再静默丢弃，写入 `_configs`。
  void updateMeta(String id, ProviderConfig config) {
    _configs[id] = config;
  }

  /// 读取指定 Provider 的配置元数据（endpoint / modelName；Key 不在其中）。
  ///
  /// 未配置的内置 Provider 返回 null（由调用方回退 [CloudProvider.defaultEndpoint]）。
  ProviderConfig? configFor(String id) => _configs[id];

  /// 从持久化存储恢复已配置 Provider 元数据（endpoint/model，非 Key）。
  ///
  /// **修复（2026-08-15）**：custom provider 持久化后重启丢失——旧实现只恢复
  /// `_configs`，未把 custom 重新 `addCustom` 到 `_custom`（重启时 [registerBuiltins]
  /// 只注册 builtin、`_custom` 为空），导致 [configuredProviders] 的 [get] 找不到
  /// 而 custom 从页面消失。现补漏：为每个非 builtin 配置重新注册 custom provider
  /// （仅补缺失，不清空运行期已添加的，避免误删在途 custom）。
  void restoreConfigs(Map<String, ProviderConfig> configs) {
    _configs
      ..clear()
      ..addAll(configs);
    for (final entry in configs.entries) {
      if (!isBuiltin(entry.key) &&
          !_custom.any((p) => p.id == entry.key)) {
        _custom.add(CustomEndpointProvider(null, entry.key));
      }
    }
  }

  /// 可持久化的配置元数据快照（endpoint/model，**不含** API Key）。
  Map<String, ProviderConfig> persistableConfigs() => Map.of(_configs);

  /// 按 id 取 Provider；不存在返回 null。
  CloudProvider? get(String id) {
    for (final p in list()) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// 全部 Provider（builtins + 显式添加的 custom）。
  List<CloudProvider> list() => [..._builtins, ..._custom];

  /// 移除 Provider；内置（builtin）与 custom 均可移除（2026-08-15：内置可删除）。
  ///
  /// - **custom**：从 `_custom` 移除，并清除配置元数据。
  /// - **builtin**：从 `_builtins` 移除 + 记录到 [_deletedBuiltinIds]（持久化删除，
  ///   重启经 [restoreDeletedBuiltins] 不恢复），并清除配置元数据。
  bool remove(String id) {
    final customTarget = _custom.where((p) => p.id == id).toList();
    if (customTarget.isNotEmpty) {
      _custom.remove(customTarget.first);
      _configs.remove(id); // 同步清除配置元数据
      return true;
    }
    final builtinTarget = _builtins.where((p) => p.id == id).toList();
    if (builtinTarget.isEmpty) return false; // 不存在 → 拒绝
    _builtins.remove(builtinTarget.first);
    _deletedBuiltinIds.add(id); // 持久化删除标记：重启后不恢复该内置
    _configs.remove(id);
    return true;
  }

  /// 恢复持久化的「已删除内置」id 集合（notifier 启动恢复时注入）。
  ///
  /// 幂等：对已删内置从 `_builtins` 移除，避免重启后 [registerBuiltins] 又注册回来。
  void restoreDeletedBuiltins(Set<String> deletedIds) {
    if (deletedIds.isEmpty) return;
    _deletedBuiltinIds.addAll(deletedIds);
    _builtins.removeWhere((p) => _deletedBuiltinIds.contains(p.id));
  }

  /// 是否包含指定 id 的 Provider。
  bool contains(String id) => get(id) != null;

  /// 是否为内置 Provider（builtin 支持删除，见 [remove]）。
  bool isBuiltin(String id) => _builtins.any((p) => p.id == id);

  /// 已被用户删除的内置 Provider id（供 notifier 持久化到 SharedPreferences）。
  Set<String> get deletedBuiltinIds => Set.unmodifiable(_deletedBuiltinIds);

  /// 默认（builtin）Provider 列表，供 UI「已配置 Providers」渲染。
  List<CloudProvider> defaultProviders() => List.unmodifiable(_builtins);

  /// 已配置 Provider 列表（仅用户在添加/编辑流程中保存过 endpoint/model 的）。
  ///
  /// 供页面「已配置 Providers」渲染：**不含**仅内置但未配置的占位 Provider
  /// （无 Key 的 OpenAI/Anthropic 对用户无用且不可连接）。
  List<CloudProvider> configuredProviders() {
    return _configs.keys
        .map((id) => get(id))
        .whereType<CloudProvider>()
        .toList();
  }
}
