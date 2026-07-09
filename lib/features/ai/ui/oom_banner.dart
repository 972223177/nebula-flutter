import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/services/llm/llm_providers.dart';
import '../data/oom_monitor.dart';
import '../providers/oom_monitor_provider.dart';

/// OOM 警告横幅（09-07 SVC-04）。
///
/// 用 Container + colorScheme（非 MaterialBanner），warning=tertiaryContainer /
/// critical=errorContainer，顶部持久覆盖层。Safe 态返回 [SizedBox.shrink()]。
/// 嵌入位置由 Phase 10（ChatPage）决定（D-04）。
class OomBanner extends ConsumerWidget {
  /// 关闭按钮回调（可选，默认无操作）。
  final VoidCallback? onDismiss;

  /// 恢复按钮回调（critical 态显示；默认委托 [ModelManager.forceUnload]）。
  final VoidCallback? onRecover;

  const OomBanner({super.key, this.onDismiss, this.onRecover});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(oomMonitorProvider).status;
    return ValueListenableBuilder<OomStatus>(
      valueListenable: status,
      builder: (context, s, _) {
        if (s is OomStatusSafe) return const SizedBox.shrink();
        if (s is OomStatusCritical) return _buildCritical(context, ref);
        return _buildWarning(context);
      },
    );
  }

  Widget _buildWarning(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: AppSpacing.md,
      ),
      decoration: BoxDecoration(
        color: scheme.tertiaryContainer,
        border: Border(
          bottom: BorderSide(
            color: scheme.outlineVariant.withValues(alpha: 0.3),
          ),
        ),
      ),
      child: Row(
        children: [
          Icon(Icons.memory, color: scheme.onTertiaryContainer, size: 20),
          AppSpacing.gapSm,
          Expanded(
            child: Text(
              '内存紧张：AI 推理可能变慢，建议关闭其他应用',
              style: textTheme.bodyMedium?.copyWith(
                color: scheme.onTertiaryContainer,
              ),
            ),
          ),
          TextButton(
            onPressed: onDismiss ?? () {},
            style: TextButton.styleFrom(
              foregroundColor: scheme.onTertiaryContainer,
              minimumSize: const Size(64, AppSpacing.textButtonHeight),
            ),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  Widget _buildCritical(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: AppSpacing.md,
      ),
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        border: Border(
          bottom: BorderSide(
            color: scheme.outlineVariant.withValues(alpha: 0.3),
          ),
        ),
      ),
      child: Row(
        children: [
          Icon(Icons.warning_amber, color: scheme.onErrorContainer, size: 20),
          AppSpacing.gapSm,
          Expanded(
            child: Text(
              '内存严重不足：AI 回复已暂停，请释放内存后继续',
              style: textTheme.bodyMedium?.copyWith(
                color: scheme.onErrorContainer,
              ),
            ),
          ),
          TextButton(
            onPressed: onDismiss ?? () {},
            style: TextButton.styleFrom(
              foregroundColor: scheme.onErrorContainer,
              minimumSize: const Size(64, AppSpacing.textButtonHeight),
            ),
            child: const Text('关闭'),
          ),
          AppSpacing.gapSm,
          FilledButton(
            onPressed: onRecover ??
                () => ref.read(modelManagerProvider).forceUnload(),
            style: FilledButton.styleFrom(
              foregroundColor: scheme.onErrorContainer,
              minimumSize: const Size(64, AppSpacing.textButtonHeight),
            ),
            child: const Text('释放内存'),
          ),
        ],
      ),
    );
  }
}
