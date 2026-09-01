import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/features/model_management/data/models/model_info.dart';
import 'package:nebula_flutter/features/model_management/ui/dialogs/download_confirm_dialogs.dart';
import 'package:nebula_flutter/features/model_management/providers/model_download_notifier.dart';
import 'package:nebula_flutter/features/model_management/providers/model_provider.dart';
import 'package:nebula_flutter/core/services/llm/llm_memory_gate.dart';
import 'package:nebula_flutter/core/services/llm/llm_providers.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';
import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/widgets/notice_box.dart';
import 'package:nebula_flutter/features/model_management/ui/widgets/verify_set_default_dialog.dart';

/// 复用的 [Connectivity] 单例。
///
/// connectivity_plus 的实例持有平台通道，频繁 `Connectivity()` 新建会重复占用
/// 资源；此处复用单一实例，与 [NetworkBanner] 的写法保持一致。
final _connectivity = Connectivity();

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
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final auroraColors = theme.extension<AuroraColors>();
    final isDark = theme.brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.xs,
        vertical: AppSpacing.spacingHalf,
      ),
      decoration: BoxDecoration(
        // chip 全栈级派生：暗色下走 onDeep@0.16（与 LinearProgressIndicator bg
        // 派生同模式），light 保持 M3 规范 surfaceContainerHighest。
        color: isDark && auroraColors != null
            ? auroraColors.onDeep.withValues(alpha: 0.16)
            : scheme.surfaceContainerHighest,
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
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final auroraColors = theme.extension<AuroraColors>();
    final isDark = theme.brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.only(left: AppSpacing.xs),
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.xs,
          vertical: AppSpacing.spacingHalf,
        ),
        decoration: BoxDecoration(
          // leading 容器同源：暗色下走 onDeep@0.12 + onDeep
          // （与 smart_reply_panel AI 徽标、nebula_list_tile 派生一致）。
          color: isDark && auroraColors != null
              ? auroraColors.onDeep.withValues(alpha: 0.12)
              : scheme.secondaryContainer,
          borderRadius: BorderRadius.circular(AppSpacing.radiusXs),
        ),
        child: Text(
          '推荐设备使用',
          style: Theme.of(context)
              .textTheme
              .bodySmall
              ?.copyWith(
                color: isDark && auroraColors != null
                    ? auroraColors.onDeep
                    : scheme.onSecondaryContainer,
              ),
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
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    // 全栈级: 暗色下 LinearProgressIndicator 走极光场（color=aurora.aurora，
    // backgroundColor=onDeep@0.16），light 保持 M3 规范。
    final auroraColors = theme.extension<AuroraColors>();
    final isDark = theme.brightness == Brightness.dark;
    final progressColor =
        isDark && auroraColors != null ? auroraColors.aurora : scheme.primary;
    final progressBg = isDark && auroraColors != null
        ? auroraColors.onDeep.withValues(alpha: 0.16)
        : scheme.surfaceContainerHighest;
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
              color: progressColor,
              backgroundColor: progressBg,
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
      DownloadStatusSkipped() => const NoticeBox(
          type: NoticeType.info,
          message: '已存在相同模型（去重），已跳过下载',
        ),
      DownloadStatusError(:final detail) => NoticeBox(
          type: NoticeType.error,
          icon: Icons.error_outline,
          message: '下载失败：$detail',
        ),
      DownloadStatusPaused() => Text(
          '已暂停 — 可继续或取消',
          style: textTheme.bodyMedium,
        ),
      DownloadStatusDownloaded() => const NoticeBox(
          type: NoticeType.success,
          icon: Icons.check_circle_outline,
          message: '已下载完成',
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
    // RAM 预检（P0-4）：内存不足时拦截下载并提示，避免「白下载 + 无法加载」。
    // 口径与 ModelManager.load 完全一致；采集失败则放行（不阻塞正常用户），
    // 由 notifier 内的二次预检兜底。
    final detector = ref.read(platformCapabilityDetectorProvider);
    final model = modelInfoById(modelId);
    try {
      final availableRam = await detector.getAvailableMemoryBytes();
      if (!canLoadModel(
        availableRamBytes: availableRam,
        modelFileSizeBytes: model.sizeBytes,
      )) {
        if (context.mounted) {
          final neededMb = requiredMemoryBytes(model.sizeBytes) / (1024 * 1024);
          final haveMb = availableRam / (1024 * 1024);
          await showRamShortageDialog(
            context,
            neededMb: neededMb.toStringAsFixed(0),
            availableMb: haveMb.toStringAsFixed(0),
          );
        }
        return;
      }
    } on Object catch (_) {
      // 内存采集不可用：放行，真实安全性由 notifier 预检 + 加载门控兜底。
    }

    final results = await _connectivity.checkConnectivity();
    if (results.contains(ConnectivityResult.mobile) && context.mounted) {
      final confirmed = await showCellularConfirmDialog(
        context,
        modelName: model.name,
        size: model.sizeLabel,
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
      // 下载完成态：状态区已用「已下载完成」绿色容器表达落盘结果，动作行此处提供
      // 「设为默认 / 默认模型」切换入口，使用户可在多个已下载模型间选择要加载的模型
      // （经 [ModelProvider.setDefaultModel] 热卸载 chat 槽、下次生成按新默认重载）。
      DownloadStatusDownloaded() => _DownloadedActions(modelId: modelId),
      _ => const SizedBox.shrink(),
    };
  }
}

/// 已下载态动作：提供「设为默认 / 默认模型」切换入口。
///
/// 与 [DetectedModelCard] 切换逻辑一致——经 [ModelProvider.setDefaultModel] 写入默认
/// 模型并热卸载 chat 槽，使下次生成按新默认模型重新加载，从而支持「多个默认模型都下载后
/// 自行选择要加载的模型」（修复此前下载卡片完成态无切换入口、只能加载首个落盘模型的问题）。
class _DownloadedActions extends ConsumerWidget {
  const _DownloadedActions({required this.modelId});

  final String modelId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final providerState = ref.watch(modelProviderProvider);
    final defaultId = switch (providerState) {
      ModelProviderReady(:final defaultModelId) => defaultModelId,
      _ => null,
    };
    final isDefault = defaultId == modelId;

    return isDefault
        ? const FilledButton.tonal(
            onPressed: null,
            child: Text('默认模型'),
          )
        : TextButton(
            // v14：前置完整性校验（阻塞式弹窗），通过才写默认。
            onPressed: () => showVerifyAndSetDefaultDialog(
              context,
              ref,
              modelId: modelId,
            ),
            child: const Text('设为默认'),
          );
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
