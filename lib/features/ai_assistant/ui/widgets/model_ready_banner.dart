import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:nebula_flutter/core/constants/route_paths.dart';
import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';
import 'package:nebula_flutter/core/theme/section_bg.dart';
import 'package:nebula_flutter/features/ai_assistant/data/models/ai_chat_state.dart'
    show AiErrorGuide;
import 'package:nebula_flutter/features/ai_assistant/providers/ai_assistant_notifier.dart'
    show aiAssistantNotifierProvider;
import 'package:nebula_flutter/features/ai_assistant/providers/model_readiness.dart';

/// 模型就绪状态条（AI 助手页输入区上方，消费 [modelReadyProvider]）。
///
/// 模型就绪已从「整页阻塞」解耦为独立异步状态（见 model_readiness.dart）：
/// 历史消息照常显示，本组件承担装载过程的**可见反馈**——
/// - [ModelReadyLoading] → spinner +「模型装载中…」；
/// - [ModelReadyError] → 错误文案 + 重试 / 引导去模型设置；
/// - [ModelReadyOk] → 不渲染（`SizedBox.shrink`）。
///
/// 云端推理经 `_doEnsureModelReady` 天然 setOk，不会进入 loading 分支，
/// 无需在此判 isCloud。
class ModelReadyBanner extends ConsumerWidget {
  const ModelReadyBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ready = ref.watch(modelReadyProvider);
    if (ready is ModelReadyOk) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final auroraColors = theme.extension<AuroraColors>();
    // 加载过渡类全栈级派生（模式 D）：暗色 accent 走 auroraColors.aurora，
    // light 保持 M3 规范 primary。
    final accent =
        isDark && auroraColors != null ? auroraColors.aurora : scheme.primary;
    final mutedStyle = theme.textTheme.bodySmall
        ?.copyWith(color: scheme.onSurfaceVariant);

    final Widget content = switch (ready) {
      ModelReadyLoading() => Row(
          children: [
            SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2, color: accent),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(child: Text('模型装载中…', style: mutedStyle)),
          ],
        ),
      ModelReadyError() => Row(
          children: [
            Icon(Icons.error_outline, size: 16, color: scheme.error),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                ready.message,
                style: mutedStyle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (ready.guide == AiErrorGuide.goToModelSetup)
              TextButton(
                onPressed: () => context.push(RoutePaths.modelSetup),
                child: const Text('去设置'),
              ),
            if (ready.guide == AiErrorGuide.goToAiProviders)
              TextButton(
                onPressed: () => context.push(RoutePaths.aiProviders),
                child: const Text('去配置'),
              ),
            TextButton(
              onPressed: () => ref
                  .read(aiAssistantNotifierProvider.notifier)
                  .retryModelReady(),
              child: const Text('重试'),
            ),
          ],
        ),
      ModelReadyOk() => const SizedBox.shrink(), // 不可达（入口已短路）
    };

    return Container(
      width: double.infinity,
      color: sectionBg(context),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: AppSpacing.xs,
      ),
      child: content,
    );
  }
}
