import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/model_info.dart';
import '../dialogs/download_confirm_dialogs.dart';
import '../../providers/model_download_notifier.dart';
import '../../../../core/theme/app_spacing.dart';

/// 单模型下载卡片（状态驱动按钮 + 进度 UI）。
///
/// 消费 [ModelDownloadNotifier] 的 [DownloadStatus] 密封态渲染来源徽章、元信息、
/// 进度条与暂停/继续/取消/重试按钮。蜂窝网络下载前经 [CellularConfirmDialog] 确认。
class ModelDownloadCard extends ConsumerWidget {
  /// [modelId] 对应 [kModelScopeModels] 中的模型 id。
  const ModelDownloadCard({
    super.key,
    required this.modelId,
    this.isRecommended = false,
  });

  final String modelId;
  final bool isRecommended;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(modelDownloadNotifierProvider(modelId));
    final model = modelInfoById(modelId);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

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
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.inventory_2, color: scheme.onSurfaceVariant),
                AppSpacing.gapSm,
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(model.name, style: textTheme.titleMedium),
                      const SizedBox(height: AppSpacing.xs),
                      Wrap(
                        spacing: AppSpacing.xs,
                        runSpacing: AppSpacing.xs,
                        children: [
                          if (isRecommended) _RecommendedChip(),
                          _SourceBadge(),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            AppSpacing.gapMd,
            Text(model.metaLine, style: textTheme.bodyMedium),
            AppSpacing.gapMd,
            _StatusSection(status: status),
            AppSpacing.gapMd,
            _ActionRow(modelId: modelId, status: status),
          ],
        ),
      ),
    );
  }
}

/// 来源徽章（ModelScope 单源）。
class _SourceBadge extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.xs,
        vertical: AppSpacing.xs / 2,
      ),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(AppSpacing.radiusXs),
      ),
      child: Text(
        '来源：ModelScope（魔搭社区）',
        style: Theme.of(context)
            .textTheme
            .bodySmall
            ?.copyWith(color: scheme.onSurfaceVariant),
      ),
    );
  }
}

/// 推荐设备使用指示器（RAM 路由默认模型）。
class _RecommendedChip extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(left: AppSpacing.xs),
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.xs,
          vertical: AppSpacing.xs / 2,
        ),
        decoration: BoxDecoration(
          color: scheme.secondaryContainer,
          borderRadius: BorderRadius.circular(AppSpacing.radiusXs),
        ),
        child: Text(
          '推荐设备使用',
          style: Theme.of(context)
              .textTheme
              .bodySmall
              ?.copyWith(color: scheme.onSecondaryContainer),
        ),
      ),
    );
  }
}

/// 状态区：进度 / 校验 / 去重 / 错误。
class _StatusSection extends StatelessWidget {
  const _StatusSection({required this.status});

  final DownloadStatus status;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return switch (status) {
      DownloadStatusDownloading(
        :final percent,
        :final received,
        :final total,
        :final speedBps,
        :final etaSec
      ) =>
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LinearProgressIndicator(
              value: percent,
              color: scheme.primary,
              backgroundColor: scheme.surfaceContainerHighest,
            ),
            AppSpacing.gapSm,
            // 固定两行结构，避免速度/ETA 宽度变化引起换行导致高度抖动：
            // 每行左右锚定，信息只在各自一侧伸缩，行数与高度恒定。
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(_pct(percent), style: textTheme.bodyMedium),
                Text(
                  '${_fmtBytes(received)} / ${_fmtBytes(total)}',
                  style: textTheme.bodyMedium,
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  _fmtSpeed(speedBps),
                  style: textTheme.bodySmall
                      ?.copyWith(color: scheme.onSurfaceVariant),
                ),
                Text(
                  '剩余 ${_fmtEta(etaSec)}',
                  style: textTheme.bodySmall
                      ?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ],
        ),
      DownloadStatusVerifying() => Text(
          '校验文件完整性…',
          style: textTheme.bodyMedium,
        ),
      DownloadStatusSkipped() => Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: scheme.secondaryContainer,
            borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
          ),
          child: Text(
            '已存在相同模型（去重），已跳过下载',
            style: textTheme.bodyMedium
                ?.copyWith(color: scheme.onSecondaryContainer),
          ),
        ),
      DownloadStatusError(:final detail) => Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: scheme.errorContainer,
            borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
          ),
          child: Row(
            children: [
              Icon(Icons.error_outline, color: scheme.error),
              AppSpacing.gapSm,
              Expanded(
                child: Text(
                  '下载失败：$detail',
                  style: textTheme.bodyMedium
                      ?.copyWith(color: scheme.onErrorContainer),
                ),
              ),
            ],
          ),
        ),
      DownloadStatusPaused() => Text(
          '已暂停 — 可继续或取消',
          style: textTheme.bodyMedium,
        ),
      DownloadStatusDownloaded() => Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: scheme.tertiaryContainer,
            borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
          ),
          child: Row(
            children: [
              Icon(Icons.check_circle_outline, color: scheme.tertiary),
              AppSpacing.gapSm,
              Text(
                '已下载完成',
                style: textTheme.bodyMedium
                    ?.copyWith(color: scheme.onTertiaryContainer),
              ),
            ],
          ),
        ),
      _ => const SizedBox.shrink(),
    };
  }
}

/// 动作行：严格状态驱动。
class _ActionRow extends ConsumerWidget {
  const _ActionRow({required this.modelId, required this.status});

  final String modelId;
  final DownloadStatus status;

  Future<void> _onStart(BuildContext context, WidgetRef ref) async {
    final results = await Connectivity().checkConnectivity();
    if (results.contains(ConnectivityResult.mobile) && context.mounted) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (_) => CellularConfirmDialog(
          modelName: modelInfoById(modelId).name,
          size: modelInfoById(modelId).sizeLabel,
        ),
      );
      if (confirmed != true) return;
    }
    ref.read(modelDownloadNotifierProvider(modelId).notifier).start();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(modelDownloadNotifierProvider(modelId).notifier);

    return switch (status) {
      DownloadStatusIdle() || DownloadStatusCanceled() => FilledButton(
          onPressed: () => _onStart(context, ref),
          child: const Text('下载模型'),
        ),
      DownloadStatusDownloading() => Row(
          children: [
            TextButton(
              onPressed: notifier.pause,
              child: const Text('暂停下载'),
            ),
            TextButton(
              onPressed: notifier.cancel,
              child: const Text('取消下载'),
            ),
          ],
        ),
      DownloadStatusPaused() => Row(
          children: [
            FilledButton(
              onPressed: () => _onStart(context, ref),
              child: const Text('继续下载'),
            ),
            TextButton(
              onPressed: notifier.cancel,
              child: const Text('取消下载'),
            ),
          ],
        ),
      DownloadStatusError() => FilledButton(
          onPressed: notifier.retry,
          child: const Text('重试下载'),
        ),
      // 下载完成态由状态区「已下载完成」绿色容器表达，动作行不再渲染按钮，
      // 避免完成提示与按钮同时出现。
      DownloadStatusDownloaded() => const SizedBox.shrink(),
      _ => const SizedBox.shrink(),
    };
  }
}

String _pct(double percent) => '${(percent * 100).toStringAsFixed(0)}%';

String _fmtBytes(int bytes) {
  if (bytes >= 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)}GB';
  }
  return '${(bytes / (1024 * 1024)).toStringAsFixed(0)}MB';
}

String _fmtSpeed(double bps) {
  if (bps >= 1024 * 1024) return '${(bps / (1024 * 1024)).toStringAsFixed(1)} MB/s';
  if (bps >= 1024) return '${(bps / 1024).toStringAsFixed(1)} KB/s';
  return '${bps.toStringAsFixed(0)} B/s';
}

String _fmtEta(int sec) {
  if (sec <= 0) return '—';
  final m = sec ~/ 60;
  final s = sec % 60;
  if (m > 0) return '$m 分 $s 秒';
  return '$s 秒';
}
