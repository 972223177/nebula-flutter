import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/notice_box.dart';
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
    return NoticeBox(
      type: NoticeType.warning,
      variant: NoticeVariant.banner,
      icon: Icons.memory,
      message: '内存紧张：AI 推理可能变慢，建议关闭其他应用',
      actions: [
        TextButton(
          onPressed: onDismiss ?? () {},
          style: TextButton.styleFrom(
            foregroundColor: Theme.of(context).colorScheme.onTertiaryContainer,
            minimumSize: const Size(64, AppSpacing.textButtonHeight),
          ),
          child: const Text('关闭'),
        ),
      ],
    );
  }

  Widget _buildCritical(BuildContext context, WidgetRef ref) {
    return NoticeBox(
      type: NoticeType.error,
      variant: NoticeVariant.banner,
      icon: Icons.warning_amber,
      message: '内存严重不足：AI 回复已暂停，请释放内存后继续',
      actions: [
        TextButton(
          onPressed: onDismiss ?? () {},
          style: TextButton.styleFrom(
            foregroundColor: Theme.of(context).colorScheme.onErrorContainer,
            minimumSize: const Size(64, AppSpacing.textButtonHeight),
          ),
          child: const Text('关闭'),
        ),
        FilledButton(
          onPressed: onRecover ??
              () => ref.read(modelManagerProvider).forceUnload(),
          style: FilledButton.styleFrom(
            foregroundColor: Theme.of(context).colorScheme.onErrorContainer,
            minimumSize: const Size(64, AppSpacing.textButtonHeight),
          ),
          child: const Text('释放内存'),
        ),
      ],
    );
  }
}
