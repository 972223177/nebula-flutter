import 'package:flutter/material.dart';

import '../../../../core/theme/app_spacing.dart';

/// 对话框按钮统一最小尺寸（避免误触，符合 M3 触摸目标）。
const Size _dialogButtonMinSize = Size(64, AppSpacing.textButtonHeight);

/// 蜂窝网络下载确认 Dialog。
class CellularConfirmDialog extends StatelessWidget {
  const CellularConfirmDialog({
    super.key,
    required this.modelName,
    required this.size,
    this.onConfirm,
  });

  final String modelName;
  final String size;
  final VoidCallback? onConfirm;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppSpacing.radiusXl)),
      insetPadding:
          const EdgeInsets.symmetric(horizontal: 40, vertical: 24),
      titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
      contentPadding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
      actionsPadding: const EdgeInsets.fromLTRB(8, 0, 24, 24),
      title: Text('使用蜂窝网络下载？', style: textTheme.titleLarge),
      content: Text(
        '当前为蜂窝网络，下载可能消耗流量。是否继续下载 '
        '$modelName（$size）？',
        style: textTheme.bodyMedium,
      ),
      actions: [
        FilledButton(
          style: FilledButton.styleFrom(
            minimumSize: _dialogButtonMinSize,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          onPressed: () {
            onConfirm?.call();
            Navigator.pop(context, true);
          },
          child: const Text('继续下载'),
        ),
        TextButton(
          style: TextButton.styleFrom(
            minimumSize: _dialogButtonMinSize,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          onPressed: () => Navigator.pop(context, false),
          child: const Text('取消'),
        ),
      ],
    );
  }
}

/// 磁盘空间不足 Dialog（MODEL-01）。
class DiskSpaceDialog extends StatelessWidget {
  const DiskSpaceDialog({
    super.key,
    required this.neededGb,
    required this.availableGb,
  });

  final String neededGb;
  final String availableGb;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppSpacing.radiusXl)),
      insetPadding:
          const EdgeInsets.symmetric(horizontal: 40, vertical: 24),
      titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
      contentPadding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
      actionsPadding: const EdgeInsets.fromLTRB(8, 0, 24, 24),
      title: Text('存储空间不足', style: textTheme.titleLarge),
      content: Text(
        '下载模型需要 $neededGb GB，当前可用 $availableGb GB。'
        '请清理空间后重试。',
        style: textTheme.bodyMedium,
      ),
      actions: [
        FilledButton(
          style: FilledButton.styleFrom(
            minimumSize: _dialogButtonMinSize,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          onPressed: () => Navigator.pop(context),
          child: const Text('我知道了'),
        ),
      ],
    );
  }
}

/// 运行内存不足 Dialog（P0-4）。
///
/// 下载前 RAM 预检失败时弹出，告知用户当前可用内存不足以加载该模型，
/// 已阻止本次下载。携带精确 MB 数值（对齐 DiskSpaceDialog 的 GB 展示风格）。
class RamShortageDialog extends StatelessWidget {
  const RamShortageDialog({
    super.key,
    required this.neededMb,
    required this.availableMb,
  });

  final String neededMb;
  final String availableMb;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppSpacing.radiusXl)),
      insetPadding:
          const EdgeInsets.symmetric(horizontal: 40, vertical: 24),
      titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
      contentPadding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
      actionsPadding: const EdgeInsets.fromLTRB(8, 0, 24, 24),
      title: Text('运行内存不足', style: textTheme.titleLarge),
      content: Text(
        '加载该模型需要约 $neededMb MB 可用内存，当前仅 $availableMb MB。'
        '内存不足将导致下载后无法加载运行，已阻止本次下载。'
        '建议选择更小体积的模型，或释放内存后重试。',
        style: textTheme.bodyMedium,
      ),
      actions: [
        FilledButton(
          style: FilledButton.styleFrom(
            minimumSize: _dialogButtonMinSize,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          onPressed: () => Navigator.pop(context),
          child: const Text('我知道了'),
        ),
      ],
    );
  }
}

/// 后台暂停提示 Dialog（iOS）。
class BackgroundPauseDialog extends StatelessWidget {
  const BackgroundPauseDialog({super.key});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppSpacing.radiusXl)),
      insetPadding:
          const EdgeInsets.symmetric(horizontal: 40, vertical: 24),
      titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
      contentPadding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
      actionsPadding: const EdgeInsets.fromLTRB(8, 0, 24, 24),
      title: Text('下载已暂停', style: textTheme.titleLarge),
      content: const Text(
        'App 进入后台，下载已自动暂停。返回前台后将自动继续。',
      ),
      actions: [
        FilledButton(
          style: FilledButton.styleFrom(
            minimumSize: _dialogButtonMinSize,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          onPressed: () => Navigator.pop(context),
          child: const Text('好的'),
        ),
      ],
    );
  }
}

/// 大文件内存风险 Dialog（手动导入区 >2GB 提示）。
class LargeFileRiskDialog extends StatelessWidget {
  const LargeFileRiskDialog({super.key});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;

    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppSpacing.radiusXl)),
      insetPadding:
          const EdgeInsets.symmetric(horizontal: 40, vertical: 24),
      titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
      contentPadding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
      actionsPadding: const EdgeInsets.fromLTRB(8, 0, 24, 24),
      title: Text('大文件内存风险提示', style: textTheme.titleLarge),
      content: const Text(
        '大于 2GB 的模型文件在加载时会占用大量内存，可能导致设备卡顿或'
        '应用崩溃。建议优先使用本页提供的轻量模型（≤700MB）。',
      ),
      actions: [
        FilledButton(
          style: FilledButton.styleFrom(
            minimumSize: _dialogButtonMinSize,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          onPressed: () => Navigator.pop(context),
          child: const Text('我知道了'),
        ),
      ],
      icon: Icon(Icons.warning_amber_rounded, color: scheme.error),
    );
  }
}
