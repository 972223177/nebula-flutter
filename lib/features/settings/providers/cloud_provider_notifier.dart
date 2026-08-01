import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nebula_flutter/core/services/llm/provider/cloud_provider.dart';
import 'package:nebula_flutter/core/services/llm/provider/cloud_provider_registry.dart';
import 'package:nebula_flutter/core/services/llm/provider/secure_provider_storage.dart';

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

  /// 初始即返回已加载态（registry 为内存同步读取，**不触网络**）。
  ///
  /// 修复：此前 `build()` 返回 [CloudProviderLoading] 且 `loadProviders` 仅由
  /// 添加/删除后调用，页面进入时状态停在 Loading → 永久「progressing」。
  @override
  CloudProviderState build() => CloudProviderLoaded(_registry.configuredProviders());

  /// 刷新已配置 Providers 元数据（非 Key；纯内存读取，不触网络）。
  Future<void> loadProviders() async {
    state = CloudProviderLoaded(_registry.configuredProviders());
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
    state = CloudProviderLoaded(_registry.configuredProviders());
  }

  /// 删除 Provider：仅允许删 Custom（builtin 拒绝），删 Key + 元数据。
  Future<bool> deleteProvider(String id) async {
    if (_registry.isBuiltin(id)) return false;
    await _storage.deleteApiKey(id);
    final removed = _registry.remove(id);
    if (removed) state = CloudProviderLoaded(_registry.configuredProviders());
    return removed;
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

/// Cloud Provider 注册表 Provider（全局共享）。
final cloudProviderRegistryProvider = Provider<CloudProviderRegistry>((ref) {
  return CloudProviderRegistry();
});

/// SecureProviderStorage Provider（全局共享）。
final secureProviderStorageProvider =
    Provider<SecureProviderStorage>((ref) => const SecureProviderStorage());

/// Cloud Provider 配置 Notifier Provider。
final cloudProviderNotifierProvider =
    NotifierProvider<CloudProviderNotifier, CloudProviderState>(
  CloudProviderNotifier.new,
);
