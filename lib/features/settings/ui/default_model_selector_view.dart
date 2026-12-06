import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/services/llm/provider/default_model_selector.dart';
import 'package:nebula_flutter/core/services/llm/provider/default_model_selector_notifier.dart';
import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';
import 'package:nebula_flutter/core/theme/section_bg.dart';
import 'package:nebula_flutter/core/theme/theme_profile.dart';

/// 默认模型选择策略 UI 段（CLOUD-06 / D-12 顶部）。
///
/// **命名注意**：本类名 `DefaultModelSelectorView`（文件
/// `default_model_selector_view.dart`），规避与 core 层 `DefaultModelSelector`
/// 类（08-03）的命名冲突。
///
/// **结构（只改 UI，不碰 core 层）**：
/// - 主选择用两枚 aurora chip 二选一（`本地` / `云端`，禁用 `Radio`），
///   经 [DefaultModelSelectorNotifier.setMode] 持久化。选中态明显高亮、
///   未选中态沉下去，避免暗色下「未选更亮」的视觉错觉。
/// - `adaptive`（自适应回落）收纳为「云端」选中后才出现的次级 chip 区，
///   消除「本地 / 云端 / 自适应」三 tab 平级互斥的错觉；它仍是合法的
///   [ModelSelectionMode] 值，仅从属于「云端」细节。
/// - 整段以 aurora 描边 + [sectionBg] 包裹，与页面其他模块（Providers
///   列表 / 高级设置）视觉分区。
class DefaultModelSelectorView extends ConsumerWidget {
  const DefaultModelSelectorView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selector = ref.watch(defaultModelSelectorProvider);
    final colors = Theme.of(context).extension<AuroraColors>();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = sectionBg(context);

    // 主选择：本地 / 云端。已存 adaptive 偏好归并到「云端」高亮。
    final isCloud = selector.mode != ModelSelectionMode.localOnly;

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: context.shapeTokens.radiusMd,
        border: Border.all(
          color: isDark
              ? colors?.aurora.withValues(alpha: 0.4) ?? Colors.transparent
              : Theme.of(context).colorScheme.outlineVariant,
        ),
      ),
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '默认模型策略',
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  color: isDark ? colors?.onDeep : null,
                  fontWeight: FontWeight.w600,
                ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              Expanded(
                child: _PrimaryChip(
                  label: '本地',
                  selected: !isCloud,
                  colors: colors,
                  isDark: isDark,
                  onTap: () => ref
                      .read(defaultModelSelectorProvider.notifier)
                      .setMode(ModelSelectionMode.localOnly),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: _PrimaryChip(
                  label: '云端',
                  selected: isCloud,
                  colors: colors,
                  isDark: isDark,
                  onTap: () {
                    // 选云端：沿用已存回落偏好（adaptive 保持，否则 specificCloud）。
                    ref
                        .read(defaultModelSelectorProvider.notifier)
                        .setMode(
                          selector.mode == ModelSelectionMode.adaptive
                              ? ModelSelectionMode.adaptive
                              : ModelSelectionMode.specificCloud,
                        );
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            isCloud
                ? '始终使用指定云端 Provider'
                : '始终使用设备端本地模型',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: isDark
                      ? colors?.onDeepMuted
                      : Theme.of(context).colorScheme.onSurfaceVariant,
                ),
          ),
          if (isCloud) ...[
            const SizedBox(height: AppSpacing.md),
            _CloudFallbackChips(
              selector: selector,
              colors: colors,
              isDark: isDark,
              onPick: (mode) => ref
                  .read(defaultModelSelectorProvider.notifier)
                  .setMode(mode),
            ),
          ],
        ],
      ),
    );
  }
}

/// 「云端回落策略」次级 chip 区（仅云端选中时显示）。
///
/// 提供 `始终云端` / `自适应` 两枚 chip，对应 [ModelSelectionMode]
/// 的 [ModelSelectionMode.specificCloud] / [ModelSelectionMode.adaptive]。
/// 选中态高亮、未选态沉下去（与主选择同语言）。
class _CloudFallbackChips extends StatelessWidget {
  final DefaultModelSelector selector;
  final AuroraColors? colors;
  final bool isDark;
  final void Function(ModelSelectionMode) onPick;

  const _CloudFallbackChips({
    required this.selector,
    required this.colors,
    required this.isDark,
    required this.onPick,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isAdaptive = selector.mode == ModelSelectionMode.adaptive;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '云端回落策略',
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: isDark ? colors?.onDeep : scheme.primary,
                fontWeight: FontWeight.w600,
              ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          spacing: AppSpacing.sm,
          children: [
            _Chip(
              label: '始终云端',
              selected: !isAdaptive,
              colors: colors,
              isDark: isDark,
              onTap: () => onPick(ModelSelectionMode.specificCloud),
            ),
            _Chip(
              label: '自适应',
              selected: isAdaptive,
              colors: colors,
              isDark: isDark,
              onTap: () => onPick(ModelSelectionMode.adaptive),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          isAdaptive
              ? '云端支持规划时使用云端，否则回落本地'
              : '始终使用指定云端 Provider',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: isDark
                    ? colors?.onDeepMuted
                    : scheme.onSurfaceVariant,
              ),
        ),
      ],
    );
  }
}

/// 主选择 chip（大号，本地 / 云端二态）。
///
/// 选中态：aurora 实描边 + aurora/onDeep 高亮前景 + 轻填充（明显发亮）；
/// 未选态：极弱描边 + 暗淡前景（沉入背景）。
class _PrimaryChip extends StatelessWidget {
  final String label;
  final bool selected;
  final AuroraColors? colors;
  final bool isDark;
  final VoidCallback onTap;

  const _PrimaryChip({
    required this.label,
    required this.selected,
    required this.colors,
    required this.isDark,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fg = isDark
        ? (selected ? colors?.onDeep ?? scheme.onSurface : colors?.onDeepMuted)
        : (selected ? scheme.onPrimaryContainer : scheme.onSurfaceVariant);
    final bg = isDark
        ? (selected
            ? colors?.aurora.withValues(alpha: 0.16)
            : colors?.onDeep.withValues(alpha: 0.04))
        : (selected ? scheme.primaryContainer : scheme.surfaceContainerHighest);
    final border = selected
        ? (isDark
            ? colors?.aurora ?? scheme.primary
            : scheme.primary)
        : (isDark
            ? colors?.onDeep.withValues(alpha: 0.12) ?? scheme.outlineVariant
            : scheme.outlineVariant);
    return InkWell(
      onTap: onTap,
      borderRadius: context.shapeTokens.radiusSm,
      child: Container(
        height: AppSpacing.textButtonHeight,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: context.shapeTokens.radiusSm,
          border: Border.all(color: border, width: selected ? 1.5 : 1),
        ),
        child: Text(
          label,
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: fg,
                fontWeight: selected ? FontWeight.w700 : FontWeight.normal,
              ),
        ),
      ),
    );
  }
}

/// 次级回落 chip（小号，直角圆角 8，与主选择同高亮语言）。
class _Chip extends StatelessWidget {
  final String label;
  final bool selected;
  final AuroraColors? colors;
  final bool isDark;
  final VoidCallback onTap;

  const _Chip({
    required this.label,
    required this.selected,
    required this.colors,
    required this.isDark,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fg = isDark
        ? (selected ? colors?.onDeep ?? scheme.onSurface : colors?.onDeepMuted)
        : (selected ? scheme.onPrimaryContainer : scheme.onSurfaceVariant);
    final bg = isDark
        ? (selected
            ? colors?.aurora.withValues(alpha: 0.16)
            : colors?.onDeep.withValues(alpha: 0.04))
        : (selected ? scheme.primaryContainer : scheme.surfaceContainerHighest);
    final border = selected
        ? (isDark ? colors?.aurora ?? scheme.primary : scheme.primary)
        : (isDark
            ? colors?.onDeep.withValues(alpha: 0.12) ?? scheme.outlineVariant
            : scheme.outlineVariant);
    return InkWell(
      onTap: onTap,
      borderRadius: context.shapeTokens.radiusSm,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.xs,
        ),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: context.shapeTokens.radiusSm,
          border: Border.all(color: border, width: selected ? 1.5 : 1),
        ),
        child: Text(
          label,
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: fg,
                fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
              ),
        ),
      ),
    );
  }
}
