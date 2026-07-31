import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';
import 'package:nebula_flutter/features/model_management/data/repositories/model_scanner.dart';
import 'package:nebula_flutter/features/model_management/ui/dialogs/download_confirm_dialogs.dart';

/// 手动导入引导区（08-07）。
///
/// 展示模型目录路径 + 复制按钮 + iOS 沙盒风险 + >2GB 弹窗 + 刷新扫描。
/// 纯 UI：扫描动作委托 [ModelScanNotifier]，结果经 `ref.watch` 流入已检测列表。
class ManualModeGuide extends ConsumerStatefulWidget {
  const ManualModeGuide({super.key});

  @override
  ConsumerState<ManualModeGuide> createState() => _ManualModeGuideState();
}

/// 手动导入引导区状态（缓存目录路径 Future，避免每次 build 重建）。
class _ManualModeGuideState extends ConsumerState<ManualModeGuide> {
  /// 解析应用私有模型目录路径（供展示与复制）。
  Future<String> _modelsPath() async {
    final support = await getApplicationSupportDirectory();
    return '${support.path}/models';
  }

  late final Future<String> _pathFuture;

  @override
  void initState() {
    super.initState();
    _pathFuture = _modelsPath();
  }

  @override
  Widget build(BuildContext context) {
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
    final scan = ref.watch(modelScanNotifierProvider);

    return Card(
      margin: AppSpacing.cardMargin,
      color: cardColor,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppSpacing.radiusMd)),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '将 GGUF 模型文件放入以下目录后点击「刷新扫描」：',
              style: textTheme.bodyMedium,
            ),
            AppSpacing.gapMd,
            FutureBuilder<String>(
              future: _pathFuture,
              builder: (context, snap) {
                final path = snap.data ?? '';
                return Row(
                  children: [
                    Icon(Icons.folder, color: scheme.onSurfaceVariant),
                    AppSpacing.gapSm,
                    Expanded(
                      child: Text(
                        path.isEmpty ? '模型目录' : path,
                        style: textTheme.bodyMedium,
                      ),
                    ),
                    TextButton(
                      onPressed: path.isEmpty
                          ? null
                          : () {
                              Clipboard.setData(ClipboardData(text: path));
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('已复制路径')),
                              );
                            },
                      child: const Text('复制'),
                    ),
                  ],
                );
              },
            ),
            AppSpacing.gapMd,
            Text(
              'iOS 沙盒限制：模型文件必须放在 App 私有目录内，放入沙盒外路径'
              '（如「文件」App 共享区）将无法读取。',
              style: textTheme.bodySmall
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
            AppSpacing.gapSm,
            TextButton(
              onPressed: () => showLargeFileRiskDialog(context),
              child: const Text('查看大文件风险'),
            ),
            AppSpacing.gapMd,
            FilledButton.tonal(
              onPressed: scan is ModelScanScanning
                  ? null
                  : () =>
                      ref.read(modelScanNotifierProvider.notifier).scan(),
              child: const Text('刷新扫描'),
            ),
            if (scan is ModelScanScanning) ...[
              AppSpacing.gapMd,
              Text('正在扫描模型目录…', style: textTheme.bodyMedium),
            ] else if (scan is ModelScanDone && scan.models.isEmpty) ...[
              AppSpacing.gapMd,
              Text(
                '未扫描到新的 GGUF 模型文件。',
                style: textTheme.bodyMedium,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
