import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nebula_flutter/core/theme/app_spacing.dart';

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
                            color: scheme.primary,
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
    );
  }
}

/// 系统返回键处理器。
///
/// [LoadingBarrier] 是 builder 层的 overlay（不在任何 Route 内），普通 [PopScope]
/// 拦截不到系统返回键。此 dispatcher 通过根返回回调兜底：当处于根页面、GoRouter
/// 子 dispatcher 无法 pop 时，若遮罩激活则先关闭遮罩而非退出 App；遮罩未激活时
/// 回调返回 false，由默认行为处理（退出 App）。不影响正常导航的返回逻辑。
class LoadingBarrierBackDispatcher extends RootBackButtonDispatcher {
  final WidgetRef _ref;
  LoadingBarrierBackDispatcher(this._ref);

  /// 注册根返回回调。在 [MaterialApp.router] 构建前调用一次即可。
  void install() {
    addCallback(_handlePop);
  }

  Future<bool> _handlePop() async {
    final op = _ref.read(operationNotifierProvider);
    if (op.isActive) {
      _ref.read(operationNotifierProvider.notifier).stop();
      return true;
    }
    return false;
  }
}
