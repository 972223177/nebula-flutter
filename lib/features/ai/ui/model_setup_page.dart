import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/services/llm/llm_providers.dart';
import '../../../core/theme/app_spacing.dart';
import '../providers/model_setup_notifier.dart';

/// 模型设置页（INFRA-05 诚实降级说明页）。
///
/// **纯 UI**：不持有 Notifier、不在 initState/build 触发副作用。
/// 检测由 [ModelSetupNotifier.build] 在构造时自动完成，本页仅
/// `ref.watch(modelSetupNotifierProvider)` 渲染三态。
class ModelSetupPage extends ConsumerWidget {
  const ModelSetupPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(modelSetupNotifierProvider);
    final notifier = ref.read(modelSetupNotifierProvider.notifier);

    // 纯 UI 导航返回（W2 合规）：返回不触发任何业务状态变更。
    void onBack() => context.pop();

    return Scaffold(
      body: switch (state) {
        ModelSetupInitial() || ModelSetupChecking() =>
          const Center(child: CircularProgressIndicator()),
        ModelSetupUnsupported(:final reason) =>
          _UnsupportedView(reason: reason, onBack: onBack),
        ModelSetupSupported() => const _ModelSetupPlaceholder(),
        ModelSetupUnavailable(:final errorDetail) => _UnavailableView(
            errorDetail: errorDetail,
            onRetry: notifier.retry,
            onBack: onBack,
          ),
      },
    );
  }
}

/// 设备不支持分支（UI-SPEC Page 1）。
class _UnsupportedView extends StatelessWidget {
  final String reason;
  final VoidCallback onBack;

  const _UnsupportedView({required this.reason, required this.onBack});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final scheme = theme.colorScheme;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            child: Padding(
              padding: AppSpacing.pageHorizontal,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.center,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.device_unknown,
                    size: 64,
                    color: scheme.primary,
                  ),
                  AppSpacing.gapXxl,
                  Text(
                    '您的设备暂不支持 AI 功能',
                    style: textTheme.titleLarge,
                    textAlign: TextAlign.center,
                  ),
                  AppSpacing.gapLg,
                  Text(
                    '您的设备暂不支持此功能：$reason',
                    style: textTheme.bodyMedium,
                    textAlign: TextAlign.center,
                  ),
                  AppSpacing.gapLg,
                  Text(
                    'AI 功能在设备本地运行，无需联网即可使用。当前设备不满足最低运行条件，后续版本可能支持更多设备。',
                    style: textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  AppSpacing.gapXl,
                  OutlinedButton(
                    onPressed: onBack,
                    child: const Text('返回'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 推理引擎不可用分支（UI-SPEC Page 2）。
class _UnavailableView extends StatelessWidget {
  final String errorDetail;
  final Future<void> Function() onRetry;
  final VoidCallback onBack;

  const _UnavailableView({
    required this.errorDetail,
    required this.onRetry,
    required this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final scheme = theme.colorScheme;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            child: Padding(
              padding: AppSpacing.pageHorizontal,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.center,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.error_outline,
                    size: 64,
                    color: scheme.primary,
                  ),
                  AppSpacing.gapXxl,
                  Text(
                    'AI 功能暂时不可用',
                    style: textTheme.titleLarge,
                    textAlign: TextAlign.center,
                  ),
                  AppSpacing.gapLg,
                  Text(
                    'AI 推理引擎加载失败，或设备上暂无可用模型文件。',
                    style: textTheme.bodyMedium,
                    textAlign: TextAlign.center,
                  ),
                  AppSpacing.gapLg,
                  // 错误详情 Card（errorContainer 背景，radiusMd，md/lg 内边距）。
                  Card(
                    color: scheme.errorContainer,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.md,
                        AppSpacing.lg,
                        AppSpacing.md,
                        AppSpacing.lg,
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.error_outline,
                            color: scheme.error,
                            size: 20,
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: Text(
                              errorDetail,
                              style: textTheme.bodyMedium?.copyWith(
                                color: scheme.onErrorContainer,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  AppSpacing.gapLg,
                  Text(
                    '请检查网络连接后重试，或前往设置查看支持的设备要求。',
                    style: textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  AppSpacing.gapXl,
                  FilledButton(
                    onPressed: onRetry,
                    child: const Text('重试检测'),
                  ),
                  AppSpacing.gapLg,
                  OutlinedButton(
                    onPressed: onBack,
                    child: const Text('返回'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 设备支持分支占位（Phase 8 填充完整模型设置 UI）。
class _ModelSetupPlaceholder extends StatelessWidget {
  const _ModelSetupPlaceholder();

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Scaffold(
      body: Center(
        child: Text(
          '模型设置（即将推出）',
          style: textTheme.bodyMedium,
        ),
      ),
    );
  }
}
