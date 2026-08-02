import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/services/llm/provider/cloud_provider_registry.dart';
import 'package:nebula_flutter/core/services/llm/llm_providers.dart';
import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';
import 'package:nebula_flutter/core/widgets/nebula_app_bar.dart';
import 'package:nebula_flutter/core/widgets/nebula_scaffold.dart';
import 'package:nebula_flutter/features/settings/providers/cloud_provider_notifier.dart';
import 'package:nebula_flutter/features/settings/ui/default_model_selector_view.dart';
import 'package:nebula_flutter/features/settings/ui/provider_card.dart';
import 'package:nebula_flutter/features/settings/ui/provider_edit_sheet.dart';

/// Cloud Provider 设置页（CLOUD-07 / D-12）。
///
/// 顶部 [DefaultModelSelectorView]；中部已配置 Providers（[ProviderCard] 列表，
/// 经 `ref.watch(cloudProviderNotifierProvider)`）；底部「+ 添加提供商」。
/// 页面纯 UI（[ConsumerWidget]），状态全部经 Notifier。
class AIProvidersSettingsPage extends ConsumerWidget {
  const AIProvidersSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(cloudProviderNotifierProvider);
    final registry = ref.watch(cloudProviderRegistryProvider);
    final colors = Theme.of(context).extension<AuroraColors>();
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return NebulaScaffold(
      appBar: const NebulaAppBar(titleText: '云端 AI 提供商'),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
        children: [
          const DefaultModelSelectorView(),
          AppSpacing.gapLg,
          _sectionTitle(context, '已配置 Providers'),
          _buildProvidersSection(state, registry, colors),
          AppSpacing.gapLg,
          _buildAddButton(context, ref, colors, isDark),
          AppSpacing.gapLg,
          _sectionTitle(context, '高级设置'),
          const _AdvancedSettingsSection(),
        ],
      ),
    );
  }

  /// 已配置 Providers 列表（含加载 / 错误态）。
  Widget _buildProvidersSection(
    CloudProviderState state,
    CloudProviderRegistry registry,
    AuroraColors? colors,
  ) {
    return switch (state) {
      CloudProviderLoading() => const Padding(
          padding: EdgeInsets.all(AppSpacing.lg),
          child: LinearProgressIndicator(),
        ),
      CloudProviderError(:final message) => Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Text(message, style: TextStyle(color: colors?.danger)),
        ),
      CloudProviderLoaded(:final providers) => Column(
          children: [
            for (final p in providers)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                child: ProviderCard(
                  provider: p,
                  isBuiltin: registry.isBuiltin(p.id),
                ),
              ),
          ],
        ),
    };
  }

  Widget _buildAddButton(
    BuildContext context,
    WidgetRef ref,
    AuroraColors? colors,
    bool isDark,
  ) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
      child: FilledButton.icon(
        style: FilledButton.styleFrom(
          backgroundColor: isDark
              ? colors?.onDeep.withValues(alpha: 0.16)
              : scheme.primaryContainer,
          foregroundColor: isDark ? colors?.onDeep : scheme.onPrimaryContainer,
        ),
        onPressed: () async {
          await ProviderEditSheet.show(context, ref);
          ref.read(cloudProviderNotifierProvider.notifier).loadProviders();
        },
        icon: Icon(
          Icons.add,
          color: isDark ? colors?.aurora : scheme.primary,
        ),
        label: const Text('添加提供商'),
      ),
    );
  }

  Widget _sectionTitle(BuildContext context, String title) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(
        left: AppSpacing.lg,
        right: AppSpacing.lg,
        top: AppSpacing.lg,
        bottom: AppSpacing.sm,
      ),
      child: Text(
        title,
        style: Theme.of(context).textTheme.titleSmall?.copyWith(
          color: scheme.primary,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// 高级设置区（隐私模式 / 自动加载 / 闲置卸载，复用 Phase 4/7 设置项）。
///
/// 本轮为占位骨架：具体开关在后续 phase 接入实际 Provider 状态后启用。
class _AdvancedSettingsSection extends StatelessWidget {
  const _AdvancedSettingsSection();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      children: [
        ListTile(
          dense: true,
          leading: Icon(Icons.privacy_tip_outlined, color: scheme.onSurfaceVariant),
          title: const Text('隐私模式'),
          subtitle: const Text('不在日志中记录发送给云端的消息'),
        ),
        ListTile(
          dense: true,
          leading: Icon(Icons.auto_awesome, color: scheme.onSurfaceVariant),
          title: const Text('自动加载'),
          subtitle: const Text('启动时自动加载已配置的云端模型'),
        ),
        ListTile(
          dense: true,
          leading: Icon(Icons.power_settings_new, color: scheme.onSurfaceVariant),
          title: const Text('闲置卸载'),
          subtitle: const Text('云端模型闲置一段时间后自动释放'),
        ),
      ],
    );
  }
}
