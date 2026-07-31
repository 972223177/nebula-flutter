import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';
import 'package:nebula_flutter/core/widgets/app_glow.dart';

/// 全局异步操作状态。
class OperationState {
  final bool isActive;
  final String? message;
  const OperationState({this.isActive = false, this.message});
}

/// 管理全局异步操作的 loading 状态。
///
/// 由 [Ref.withLoading()] helper 驱动；[LoadingBarrier] 在 MaterialApp.router
/// builder 中 watch 此 provider，自动渲染 M3 半透明 loading 遮罩。
class OperationNotifier extends Notifier<OperationState> {
  @override
  OperationState build() => const OperationState();

  void start(String? message) =>
      state = OperationState(isActive: true, message: message);

  void stop() => state = const OperationState();
}

final operationNotifierProvider =
    NotifierProvider<OperationNotifier, OperationState>(OperationNotifier.new);

/// Ref 扩展: 在 Notifier 中用 `ref.withLoading(() => gRPC(), '提示')` 包裹异步操作。
extension RefOperationExtension on Ref {
  Future<T> withLoading<T>(Future<T> Function() fn, String? message) async {
    final op = read(operationNotifierProvider.notifier);
    op.start(message);
    try {
      return await fn();
    } finally {
      op.stop();
    }
  }
}

/// M3 loading 遮罩。
///
/// 始终渲染（0 透明度时不占布局空间），通过 [AnimatedOpacity] 控制进出场动画；
/// [IgnorePointer.ignoring] 仅在激活时拦截触摸，非激活时透传。
class LoadingBarrier extends ConsumerWidget {
  const LoadingBarrier({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final op = ref.watch(operationNotifierProvider);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    // P3 全改: 暗色下用 auroraColors.aurora 与极光场协调；light 保持 scheme.primary。
    final auroraColors = theme.extension<AuroraColors>();
    final isDark = theme.brightness == Brightness.dark;
    final loadingColor = (isDark && auroraColors != null)
        ? auroraColors.aurora
        : scheme.primary;

    // 非激活时直接丢弃子树（替换为空），使 CircularProgressIndicator 的动画
    // ticker 从渲染树移除并停止，避免 opacity=0 时仍常驻树持续消耗资源。
    // 淡入动画仍由 AnimatedOpacity 在切回激活时播放。
    if (!op.isActive) {
      return const SizedBox.shrink();
    }

    return Positioned.fill(
      child: AnimatedOpacity(
        opacity: op.isActive ? 1.0 : 0.0,
        duration: const Duration(milliseconds: 250),
        // 点击遮罩（背景）即可关闭；卡片区域单独拦截，点击卡片不关闭。
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => ref.read(operationNotifierProvider.notifier).stop(),
          child: ColoredBox(
            // M3 scrim: 32% opacity
            color: scheme.scrim.withValues(alpha: 0.32),
            child: Center(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {},
                child: AppGlow(
                  glowColor: loadingColor,
                  opacity: 0.15,
                  blur: 28,
                  borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
                  child: Card(
                    elevation: 3,
                    surfaceTintColor: scheme.surfaceTint,
                    clipBehavior: Clip.antiAlias,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
                    ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.xl,
                      AppSpacing.xl,
                      AppSpacing.xl,
                      AppSpacing.lg,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 32,
                          height: 32,
                          child: CircularProgressIndicator(
                            strokeWidth: 3,
                            color: loadingColor,
                          ),
                        ),
                        if (op.message != null) ...[
                          const SizedBox(height: AppSpacing.lg),
                          Text(
                            op.message!,
                            style: theme.textTheme.bodyLarge?.copyWith(
                              color: scheme.onSurface,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}


