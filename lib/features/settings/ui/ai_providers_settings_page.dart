import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/services/llm/provider/cloud_provider_registry.dart';
import 'package:nebula_flutter/core/services/llm/llm_providers.dart';
import 'package:nebula_flutter/core/theme/app_opacity.dart';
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

/// 高级设置区（隐私模式 / 自动加载 / 闲置卸载）。
///
/// **当前为「即将推出」禁用态**：这三个开关的副说明均描述云端模型行为，
/// 但项目现有「自动加载 / 闲置卸载」能力只覆盖本地 LocalLLM
/// （[LocalLlmResourceManager]、AIAssistant `_tryAutoLoadChatModel`），
/// 云端 runtime 是按需 `activeLlmRuntimeProvider` 即时 resolve，无常驻
/// 加载/卸载生命周期；隐私模式也无对应日志开关。故本 phase 仅展示、
/// 明确标记未启用，待 Phase 10（云端常驻模型管理）接入真实 Provider 后再启用。
class _AdvancedSettingsSection extends StatelessWidget {
  const _AdvancedSettingsSection();

  static const List<_AdvancedTile> _tiles = [
    _AdvancedTile(
      icon: Icons.privacy_tip_outlined,
      title: '隐私模式',
      subtitle: '不在日志中记录发送给云端的消息',
    ),
    _AdvancedTile(
      icon: Icons.auto_awesome,
      title: '自动加载',
      subtitle: '启动时自动加载已配置的云端模型',
    ),
    _AdvancedTile(
      icon: Icons.power_settings_new,
      title: '闲置卸载',
      subtitle: '云端模型闲置一段时间后自动释放',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final mutedFg = isDark
        ? scheme.onSurfaceVariant.withValues(alpha: AppOpacity.disabled)
        : scheme.onSurfaceVariant.withValues(alpha: AppOpacity.disabled);
    return Column(
      children: [
        for (final tile in _tiles)
          ListTile(
            dense: true,
            enabled: false,
            leading: Icon(tile.icon, color: mutedFg),
            title: Text(tile.title, style: TextStyle(color: mutedFg)),
            subtitle: Text(tile.subtitle, style: TextStyle(color: mutedFg)),
            trailing: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.xs,
                vertical: 2,
              ),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: mutedFg),
              ),
              child: Text(
                '即将推出',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: mutedFg,
                    ),
              ),
            ),
          ),
      ],
    );
  }
}

/// 高级设置占位 tile 描述（图标 / 标题 / 副说明）。
class _AdvancedTile {
  final IconData icon;
  final String title;
  final String subtitle;
  const _AdvancedTile({
    required this.icon,
    required this.title,
    required this.subtitle,
  });
}
