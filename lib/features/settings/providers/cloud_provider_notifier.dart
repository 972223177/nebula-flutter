import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nebula_flutter/core/services/llm/provider/cloud_provider.dart';
import 'package:nebula_flutter/core/utils/providers.dart';
import 'package:nebula_flutter/core/services/llm/provider/cloud_provider_registry.dart';
import 'package:nebula_flutter/core/services/llm/provider/default_model_selector.dart'
    show ModelSelectionMode;
import 'package:nebula_flutter/core/services/llm/provider/default_model_selector_notifier.dart';
import 'package:nebula_flutter/core/services/llm/provider/secure_provider_storage.dart';
import 'package:nebula_flutter/core/services/llm/llm_providers.dart';

/// Cloud Provider 配置状态（sealed，CLOUD-07）。
sealed class CloudProviderState {
  const CloudProviderState();
}

/// 已加载 Provider 元数据列表（不暴露明文 API Key——D-10 安全红线）。
final class CloudProviderLoaded extends CloudProviderState {
  final List<CloudProvider> providers;

  const CloudProviderLoaded(this.providers);
}

/// 加载 / 操作进行中。
final class CloudProviderLoading extends CloudProviderState {
  const CloudProviderLoading();
}

/// 加载 / 操作失败（error 不为 null 时展示）。
final class CloudProviderError extends CloudProviderState {
  final String message;

  const CloudProviderError(this.message);
}

/// 测试连接结果（供 UI 展示延迟徽标）。
final class CloudProviderTestResult {
  final String providerId;
  final TestResult result;

  const CloudProviderTestResult(this.providerId, this.result);
}

/// Cloud Provider 配置 Notifier（CLOUD-07）。
///
/// 依赖 [CloudProviderRegistry] + [SecureProviderStorage]，经 `ref` 在
/// [build] 中解析（Notifier 无参构造约束）。state 只持 providers **元数据**，
/// 不暴露明文 Key（D-10）。测试经 `cloudProviderNotifierProvider.overrideWith`
/// 注入 fake 依赖。
class CloudProviderNotifier extends Notifier<CloudProviderState> {
  CloudProviderRegistry get _registry => ref.read(cloudProviderRegistryProvider);
  SecureProviderStorage get _storage => ref.read(secureProviderStorageProvider);

  /// 初始即返回已加载态：从 SharedPreferences **恢复持久化的配置元数据**到
  /// registry（解决 hot reload/重启后已配置 Provider 消失），纯内存读取不触网络。
  @override
  CloudProviderState build() {
    _restoreConfigs();
    return CloudProviderLoaded(_registry.configuredProviders());
  }

  /// 刷新已配置 Providers 元数据（非 Key；纯内存读取，不触网络）。
  Future<void> loadProviders() async {
    _restoreConfigs();
    state = CloudProviderLoaded(_registry.configuredProviders());
  }

  /// 从 SharedPreferences 恢复已配置 Provider 的 endpoint/model 元数据。
  void _restoreConfigs() {
    final raw = ref.read(sharedPreferencesProvider).getString(kCloudProviderConfigsKey);
    if (raw == null) return;
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final restored = <String, ProviderConfig>{};
      for (final entry in decoded.entries) {
        final e = (entry.value as Map).cast<String, dynamic>();
        restored[entry.key] = ProviderConfig(
          providerId: entry.key,
          endpoint: (e['endpoint'] as String?) ?? '',
          modelName: (e['modelName'] as String?) ?? '',
        );
      }
      _registry.restoreConfigs(restored);
    } catch (_) {
      // 存储损坏：静默忽略，走空配置。
    }

    // 2026-08-15：恢复持久化的「已删除内置」id，使内置 Provider 删除后重启不再恢复。
    final deletedRaw =
        ref.read(sharedPreferencesProvider).getString(kDeletedBuiltinProvidersKey);
    if (deletedRaw != null) {
      try {
        final ids = (jsonDecode(deletedRaw) as List).cast<String>().toSet();
        _registry.restoreDeletedBuiltins(ids);
      } catch (_) {
        // 存储损坏：静默忽略。
      }
    }
  }

  /// 持久化当前配置元数据到 SharedPreferences（不含 API Key）。
  Future<void> _persistConfigs() async {
    final configs = _registry.persistableConfigs();
    final payload = <String, dynamic>{};
    for (final entry in configs.entries) {
      payload[entry.key] = {
        'endpoint': entry.value.endpoint,
        'modelName': entry.value.modelName,
      };
    }
    await ref
        .read(sharedPreferencesProvider)
        .setString(kCloudProviderConfigsKey, jsonEncode(payload));
  }

  /// 保存 Provider：写 Registry（custom 经 addCustom）+ 加密存 Key。
  Future<void> saveProvider(ProviderConfig config) async {
    if (!_registry.contains(config.providerId)) {
      _registry.addCustom(config);
    } else {
      // WR-02：builtin / 已添加 custom 编辑时，更新 endpoint/model 元数据，
      // 避免静默丢弃配置。
      _registry.updateMeta(config.providerId, config);
    }
    if (config.apiKey.isNotEmpty) {
      await _storage.saveApiKey(config.providerId, config.apiKey);
    }
    await _persistConfigs();
    // 断链 B 修复（2026-08-11）：用户首次配置云端 Provider（当前仍 localOnly、
    // 无任何默认）时，保存即自动设为默认，让「配置云端即生效」。若用户已有
    // 云端选择（specificCloud/adaptive），不覆盖其显式选择。
    final selector = ref.read(defaultModelSelectorProvider);
    if (selector.mode == ModelSelectionMode.localOnly &&
        selector.cloudProviderId == null &&
        config.modelName.isNotEmpty) {
      ref.read(defaultModelSelectorProvider.notifier).setCloudTarget(
            config.providerId,
            config.modelName,
          );
    }
    state = CloudProviderLoaded(_registry.configuredProviders());
  }

  /// 删除 Provider：内置（builtin）与 custom 均可删除，删 Key + 元数据。
  ///
  /// 2026-08-15：内置 Provider 也支持删除（如 anthropic）。内置删除会记录
  /// 到 [_persistDeletedBuiltins]，重启后不再恢复（见 [CloudProviderRegistry.remove]）。
  /// 若被删的是当前生效的默认 Provider（[DefaultModelSelector.cloudProviderId]），
  /// 同步清回默认选择，避免悬挂引用导致 [activeLlmRuntimeProvider] 取到 null。
  Future<bool> deleteProvider(String id) async {
    await _storage.deleteApiKey(id);
    final removed = _registry.remove(id);
    if (removed) {
      final selector = ref.read(defaultModelSelectorProvider);
      if (selector.cloudProviderId == id) {
        // 断链 C 修复（2026-08-11）：删除默认 Provider 时必须**彻底清除**云端
        // 目标并回落本地。旧实现 `setMode(selector.mode)` 原地写不清理
        // cloudProviderId，导致悬挂 id 让 `_buildCloudRuntime` 构造占位 cloud。
        ref.read(defaultModelSelectorProvider.notifier).clearCloudTarget();
      }
      await _persistConfigs();
      await _persistDeletedBuiltins();
      state = CloudProviderLoaded(_registry.configuredProviders());
    }
    return removed;
  }

  /// 持久化「已删除内置」id 列表（重启后不恢复这些内置）。
  Future<void> _persistDeletedBuiltins() async {
    final ids = _registry.deletedBuiltinIds.toList();
    await ref
        .read(sharedPreferencesProvider)
        .setString(kDeletedBuiltinProvidersKey, jsonEncode(ids));
  }

  /// 测试连接：≤1s 超时，返回 [CloudProviderTestResult]。
  Future<CloudProviderTestResult?> testConnection(String providerId) async {
    final provider = _registry.get(providerId);
    if (provider == null) return null;
    final apiKey = await _storage.readApiKey(providerId) ?? '';
    final meta = _registry.configFor(providerId);
    final result = await provider.testConnection(
      ProviderConfig(
        providerId: providerId,
        apiKey: apiKey,
        endpoint: meta?.endpoint ?? provider.defaultEndpoint,
        modelName: meta?.modelName ?? '',
      ),
    );
    return CloudProviderTestResult(providerId, result);
  }

  /// 读取某 Provider 已存的 API Key（供 EditSheet 回填，不写入 state）。
  Future<String?> readApiKey(String providerId) =>
      _storage.readApiKey(providerId);
}

/// 配置元数据持久化 key（存 endpoint/model，不含 API Key）。
const String kCloudProviderConfigsKey = 'cloud_provider_configs';

/// 「已删除内置 Provider」id 列表持久化 key（内置删除后重启不恢复）。
const String kDeletedBuiltinProvidersKey = 'deleted_builtin_providers';

/// Cloud Provider 配置 Notifier Provider。
final cloudProviderNotifierProvider =
    NotifierProvider<CloudProviderNotifier, CloudProviderState>(
  CloudProviderNotifier.new,
);
