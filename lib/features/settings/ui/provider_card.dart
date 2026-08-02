import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/services/llm/provider/cloud_provider.dart';
import 'package:nebula_flutter/core/services/llm/provider/cloud_provider_registry.dart';
import 'package:nebula_flutter/core/services/llm/provider/default_model_selector.dart';
import 'package:nebula_flutter/core/services/llm/provider/default_model_selector_notifier.dart';
import 'package:nebula_flutter/core/services/llm/llm_providers.dart';
import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';
import 'package:nebula_flutter/core/widgets/nebula_list_tile.dart';
import 'package:nebula_flutter/core/widgets/top_notification.dart';
import 'package:nebula_flutter/features/settings/providers/cloud_provider_notifier.dart';
import 'package:nebula_flutter/features/settings/ui/provider_edit_sheet.dart';
import 'package:nebula_flutter/features/settings/ui/provider_error_hint.dart';

/// 单个 Cloud Provider 卡片（CLOUD-07 / D-11）。
///
/// header（logo + name + 连接状态点）+ 详情（模型 / 端点）+ Actions
/// （设为默认 / 管理 / 测试连接 / 删除）。删除按钮仅对 Custom（[isBuiltin]
/// 判定）可见；「设为默认」标记该 Provider 为正式生效的云端端点
/// （写入 [DefaultModelSelector.cloudProviderId]，[specificCloud] 模式实际出口）。
class ProviderCard extends ConsumerWidget {
  final CloudProvider provider;
  final bool isBuiltin;

  const ProviderCard({super.key, required this.provider, required this.isBuiltin});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = Theme.of(context).extension<AuroraColors>();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;
    final cardColor = colors?.seedDeep.withValues(alpha: 0.08);
    final selector = ref.watch(defaultModelSelectorProvider);
    final registry = ref.watch(cloudProviderRegistryProvider);
    final isDefault =
        selector.mode == ModelSelectionMode.specificCloud &&
        selector.cloudProviderId == provider.id;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
      decoration: BoxDecoration(
        color: isDark
            ? cardColor
            : Theme.of(context).colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(12),
        border: isDefault
            ? Border.all(
                color: isDark ? colors!.aurora : scheme.primary,
                width: 1.5,
              )
            : null,
      ),
      child: NebulaListTile(
        backgroundColor: Colors.transparent,
        isFirstInGroup: true,
        isLastInGroup: true,
        leading: _ProviderLogo(provider: provider),
        title: Text(provider.name),
        subtitle: Text(_displayEndpoint(ref, provider)),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isDefault)
              Padding(
                padding: const EdgeInsets.only(right: AppSpacing.sm),
                child: Icon(
                  Icons.check_circle,
                  size: 18,
                  color: isDark ? colors?.aurora : scheme.primary,
                ),
              )
            else
              _SetDefaultButton(provider: provider, registry: registry),
            _CardActions(provider: provider, isBuiltin: isBuiltin),
          ],
        ),
      ),
    );
  }
}

/// 「设为默认」入口：点击将此 Provider 标记为正式生效的云端端点。
///
/// 调用 [DefaultModelSelectorNotifier.setCloudTarget]，同时把模式切到
/// [ModelSelectionMode.specificCloud] 并写入 [DefaultModelSelector.cloudProviderId]
/// + 已保存的 modelName，使 [activeLlmRuntimeProvider] 真正路由到该 Provider。
class _SetDefaultButton extends ConsumerWidget {
  final CloudProvider provider;
  final CloudProviderRegistry registry;

  const _SetDefaultButton({required this.provider, required this.registry});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    return TextButton(
      onPressed: () {
        final modelName = registry.configFor(provider.id)?.modelName ?? '';
        ref
            .read(defaultModelSelectorProvider.notifier)
            .setCloudTarget(provider.id, modelName);
        TopNotification.showSuccess('已启用 ${provider.name}');
      },
      child: Text(
        '设为默认',
        style: TextStyle(color: scheme.primary),
      ),
    );
  }
}

  /// 展示已保存配置的端点（无配置时回退内置默认端点）。
  String _displayEndpoint(WidgetRef ref, CloudProvider provider) {
    final saved = ref.read(cloudProviderRegistryProvider).configFor(provider.id);
    if (saved?.endpoint.isNotEmpty == true) return saved!.endpoint;
    return provider.defaultEndpoint;
  }

/// Provider logo（首字母 + 极光光晕）。
class _ProviderLogo extends StatelessWidget {
  final CloudProvider provider;

  const _ProviderLogo({required this.provider});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AuroraColors>();
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: 40,
      height: 40,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: colors?.onDeep.withValues(alpha: 0.16),
        boxShadow: colors != null
            ? [
                BoxShadow(
                  color: colors.aurora.withValues(alpha: 0.3),
                  blurRadius: 12,
                ),
              ]
            : null,
      ),
      child: Text(
        provider.name.characters.first.toUpperCase(),
        style: TextStyle(color: scheme.onPrimary, fontWeight: FontWeight.w600),
      ),
    );
  }
}

/// 卡片操作区：管理 / 测试连接 / 删除（Custom-only）。
class _CardActions extends ConsumerWidget {
  final CloudProvider provider;
  final bool isBuiltin;

  const _CardActions({required this.provider, required this.isBuiltin});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: '管理',
          icon: const Icon(Icons.settings_outlined),
          onPressed: () => _openEdit(context, ref),
        ),
        IconButton(
          tooltip: '测试连接',
          icon: Icon(Icons.wifi_tethering, color: scheme.primary),
          onPressed: () => _testConnection(context, ref),
        ),
        if (!isBuiltin)
          IconButton(
            tooltip: '删除',
            icon: Icon(Icons.delete_outline, color: scheme.error),
            onPressed: () => _delete(context, ref),
          ),
      ],
    );
  }

  Future<void> _openEdit(BuildContext context, WidgetRef ref) async {
    await ProviderEditSheet.show(
      context,
      ref,
      provider: provider,
      existing: true,
    );
  }

  Future<void> _testConnection(BuildContext context, WidgetRef ref) async {
    final result = await ref
        .read(cloudProviderNotifierProvider.notifier)
        .testConnection(provider.id);
    if (!context.mounted) return;
    if (result == null) {
      TopNotification.showError('未找到 Provider');
    } else if (result.result.ok) {
      TopNotification.showSuccess(
        '连接成功 · ${result.result.latency.inMilliseconds}ms',
      );
    } else {
      // 不展示原始 Exception，给可执行的用户引导。
      TopNotification.showError(formatTestError(result.result.error));
    }
  }

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final ok = await ref
        .read(cloudProviderNotifierProvider.notifier)
        .deleteProvider(provider.id);
    if (!context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(content: Text(ok ? '已删除 ${provider.name}' : '删除失败')),
    );
  }
}
