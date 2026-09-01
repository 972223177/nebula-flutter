import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/services/llm/llm_providers.dart';
import 'package:nebula_flutter/core/services/llm/model_manager.dart';
import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';
import 'package:nebula_flutter/features/model_management/data/repositories/model_scanner.dart';
import 'package:nebula_flutter/features/model_management/providers/model_provider.dart';
import 'package:nebula_flutter/features/model_management/ui/widgets/verify_set_default_dialog.dart';

/// 已检测模型卡（08-07）。
///
/// 展示名称 / 大小 / 量化 / 后端 / 状态（loaded/downloaded/error）+ 设为默认。
/// 状态由 [ModelManager.status]（ValueNotifier）与已下载 id 列表推导；
/// 仅有 [ModelProvider] 才有写入默认模型的权限。
class DetectedModelCard extends ConsumerWidget {
  /// [model] 来自 [ModelScanner] 的扫描结果。
  const DetectedModelCard({super.key, required this.model});

  final ScannedModel model;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    // Card 容器全栈级派生：暗色下走 onDeep@0.08（与 CardTheme 全局派生同源），
    // light 保持 M3 stock surfaceContainer。
    final auroraColors = theme.extension<AuroraColors>();
    final isDark = theme.brightness == Brightness.dark;
    final cardColor = isDark && auroraColors != null
        ? auroraColors.onDeep.withValues(alpha: 0.08)
        : scheme.surfaceContainer;
    final manager = ref.watch(modelManagerProvider);
    final providerState = ref.watch(modelProviderProvider);

    final defaultId = switch (providerState) {
      ModelProviderReady(:final defaultModelId) => defaultModelId,
      _ => null,
    };
    final isDefault = defaultId == model.id;
    final backend = manager.isReady ? '本地推理' : '—';

    return Card(
      margin: AppSpacing.cardMargin,
      color: cardColor,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppSpacing.radiusMd)),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(model.fileName, style: textTheme.titleMedium),
                ),
                _StatusChip(manager: manager, model: model),
              ],
            ),
            AppSpacing.gapSm,
            Text(
              '${model.sizeLabel} · ${model.quant ?? '未知'} · $backend',
              style: textTheme.bodySmall,
            ),
            AppSpacing.gapMd,
            if (isDefault)
              const FilledButton.tonal(
                onPressed: null,
                child: Text('默认模型'),
              )
            else
              TextButton(
                // v14：前置完整性校验（阻塞式弹窗），通过才写默认。
                onPressed: () => showVerifyAndSetDefaultDialog(
                  context,
                  ref,
                  modelId: model.id,
                ),
                child: const Text('设为默认'),
              ),
          ],
        ),
      ),
    );
  }
}

/// 状态 Chip：从 [ModelManager.status] 推导 loaded/downloaded/error。
class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.manager, required this.model});

  final ModelManager manager;
  final ScannedModel model;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final auroraColors = theme.extension<AuroraColors>();
    final isDark = theme.brightness == Brightness.dark;
    return ValueListenableBuilder<ModelLoadStatus>(
      valueListenable: manager.status,
      builder: (context, status, _) {
        // 状态徽标全栈级派生：暗色下已加载走 onDeep@0.16 + aurora.aurora
        // （CTA/已读/激活语义色同源），已下载走 onDeep@0.12 + onDeep
        // （leading 容器同源），加载失败保留 errorContainer（破坏性语义色合理）。
        // light 模式完全保持 M3 stock primaryContainer/secondaryContainer。
        final (label, bg, fg) = switch (status) {
          ModelLoadStatusReady()
              when manager.loadedModelId == model.id =>
            (
              '已加载',
              isDark && auroraColors != null
                  ? auroraColors.onDeep.withValues(alpha: 0.16)
                  : scheme.primaryContainer,
              isDark && auroraColors != null
                  ? auroraColors.aurora
                  : scheme.onPrimaryContainer,
            ),
          ModelLoadStatusError(:final detail) => (
            '加载失败：$detail',
            scheme.errorContainer,
            scheme.onErrorContainer,
          ),
          _ => (
            '已下载',
            isDark && auroraColors != null
                ? auroraColors.onDeep.withValues(alpha: 0.12)
                : scheme.secondaryContainer,
            isDark && auroraColors != null
                ? auroraColors.onDeep
                : scheme.onSecondaryContainer,
          ),
        };
        return Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm,
            vertical: AppSpacing.xs,
          ),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(AppSpacing.radiusXs),
          ),
          child: Text(
            label,
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: fg),
          ),
        );
      },
    );
  }
}
