import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../providers/model_provider.dart';

/// 对话框按钮统一最小尺寸（避免误触，符合 M3 触摸目标）。
const Size _dialogButtonMinSize = Size(64, AppSpacing.textButtonHeight);

/// 首次授权 Dialog（08-07，MODEL-05）。
///
/// 展示隐私声明 + [同意并启用] / [暂不使用]，写入 `ai_enabled_pref`。
/// 纯 UI：动作委托 [ModelProvider.enableAi] / [ModelProvider.disableAi]。
class FirstAuthDialog extends ConsumerWidget {
  const FirstAuthDialog({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;

    return AlertDialog(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppSpacing.radiusXl),
      ),
      insetPadding: const EdgeInsets.symmetric(horizontal: 40, vertical: 24),
      titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
      contentPadding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
      actionsPadding: const EdgeInsets.fromLTRB(8, 0, 24, 24),
      title: Text('启用 AI 智能回复', style: textTheme.titleLarge),
      content: Text(
        'AI 在设备本地运行，不上传任何消息。AI 生成内容仅供参考，'
        '不代表官方观点。',
        style: textTheme.bodyMedium,
      ),
      actions: [
        FilledButton(
          style: FilledButton.styleFrom(
            minimumSize: _dialogButtonMinSize,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          onPressed: () {
            ref.read(modelProviderProvider.notifier).enableAi();
            Navigator.pop(context, true);
          },
          child: const Text('同意并启用'),
        ),
        TextButton(
          style: TextButton.styleFrom(
            minimumSize: _dialogButtonMinSize,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          onPressed: () {
            ref.read(modelProviderProvider.notifier).disableAi();
            Navigator.pop(context, false);
          },
          child: const Text('暂不使用'),
        ),
      ],
    );
  }
}
