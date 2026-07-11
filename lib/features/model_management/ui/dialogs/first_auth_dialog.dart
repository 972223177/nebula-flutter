import 'package:flutter/material.dart';

import '../../../../core/theme/app_spacing.dart';

/// 对话框按钮统一最小尺寸（避免误触，符合 M3 触摸目标）。
const Size _dialogButtonMinSize = Size(64, AppSpacing.textButtonHeight);

/// 首次授权 Dialog（08-07，MODEL-05）。
///
/// 纯展示：仅渲染隐私声明，[同意并启用]/[暂不使用] 通过 `Navigator.pop`
/// 返回 `bool` 结果（true=同意并启用、false=暂不使用/取消），副作用由调用方
/// 统一执行，避免弹窗隐式调用 [ModelProvider.enableAi]/[disableAi] 造成多处耦合。
class FirstAuthDialog extends StatelessWidget {
  const FirstAuthDialog({super.key});

  @override
  Widget build(BuildContext context) {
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
          onPressed: () => Navigator.pop(context, true),
          child: const Text('同意并启用'),
        ),
        TextButton(
          style: TextButton.styleFrom(
            minimumSize: _dialogButtonMinSize,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          onPressed: () => Navigator.pop(context, false),
          child: const Text('暂不使用'),
        ),
      ],
    );
  }
}
