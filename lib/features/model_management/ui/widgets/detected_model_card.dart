import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/services/llm/llm_providers.dart';
import '../../../../core/services/llm/model_manager.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../data/repositories/model_scanner.dart';
import '../../providers/model_provider.dart';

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
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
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
      color: scheme.surfaceContainer,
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
                onPressed: () => ref
                    .read(modelProviderProvider.notifier)
                    .setDefaultModel(model.id),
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
    final scheme = Theme.of(context).colorScheme;
    return ValueListenableBuilder<ModelLoadStatus>(
      valueListenable: manager.status,
      builder: (context, status, _) {
        final (label, bg, fg) = switch (status) {
          ModelLoadStatusReady()
              when manager.loadedModelId == model.id =>
            ('已加载', scheme.primaryContainer, scheme.onPrimaryContainer),
          ModelLoadStatusError(:final detail) => (
            '加载失败：$detail',
            scheme.errorContainer,
            scheme.onErrorContainer,
          ),
          _ => (
            '已下载',
            scheme.secondaryContainer,
            scheme.onSecondaryContainer,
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
