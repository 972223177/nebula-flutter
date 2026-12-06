import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:nebula_flutter/core/theme/app_shape.dart';
import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';
import 'package:nebula_flutter/core/widgets/nebula_icon.dart';

/// 通用底部弹窗组件 — 全局统一 M3 视觉与交互规范。
///
/// ## Dismiss 行为约定（项目级，详见 docs/dialog-dismiss-policy.md）
///
/// 所有 helper 入口默认允许点击遮罩、下滑或系统返回键关闭,无差别支持各
/// 阶段 dismiss（包括 async sheet 的 loading 态）。
///
/// - 普通入口：`isDismissible` 默认 `true`(下滑由 `enableDrag` 控制,默认
///   也为 `true`)。
/// - Async 入口（`singleSelectAsync`）：**loading 态也允许 dismiss**,业务层
///   不应假设 onSelect 一定会"运行到底";若需在 loading 态强制保持,
///   显式传 `isDismissible: false, enableDrag: false`。
/// - 项目当前**没有**必须强制阻断用户交互的场景（2026-07 评审结论）;
///   后续如出现新场景,由使用处显式覆盖默认值。
///
/// ## 快捷工厂
/// ```dart
/// // 单选列表
/// final theme = await NebulaSheet.singleSelect<ThemeMode>(
///   context,
///   title: '选择主题',
///   values: const [('跟随系统', ThemeMode.system), ('浅色', ThemeMode.light), ('深色', ThemeMode.dark)],
/// );
///
/// // 菜单列表
/// NebulaSheet.menu(context, title: '新建', items: [
///   NebulaMenuItem(icon: Icons.group_add, title: '创建群聊', subtitle: '...', onTap: () => ...),
/// ]);
/// ```
///
/// ## 完全自定义
/// ```dart
/// NebulaSheet.show(
///   context,
///   title: '自定义',
///   builder: (_) => YourWidget(),
/// );
/// ```
class NebulaSheet {
  NebulaSheet._();

  /// 单选列表。返回选中值，取消返回 `null`。
  ///
  /// 默认点击遮罩或下滑可关闭。如需强制保持，传 [isDismissible] = false。
  static Future<T?> singleSelect<T>(
    BuildContext context, {
    String? title,
    required List<(String label, T value)> values,
    T? initial,
    bool isDismissible = true,
    Color? barrierColor,
  }) {
    return showModalBottomSheet<T>(
      context: context,
      // ★ 必须 useRootNavigator: true。GoRouter 17.x 嵌套 Navigator 架构下,
      // 默认 false 会让 sheet push 到当前 Navigator(嵌套),rootNavigator
      // 和 GoRouter.canPop() 都感知不到,系统返回键会绕过 sheet 走退出分支
      // (Android 16 上表现:直接退到桌面)。详见 docs/dialog-dismiss-policy.md。
      useRootNavigator: true,
      isDismissible: isDismissible,
      barrierColor: barrierColor ?? Theme.of(context).extension<AuroraColors>()?.barrier,
      // M3: 底部弹窗形状 topLeft/topRight 28dp 圆角，bottom 平直
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppShape.sheet)),
      ),
      // M3: 关闭拖拽手柄后默认与顶部 title 的距离 = 16dp
      showDragHandle: true,
      builder: (ctx) => _SheetScaffold(
        title: title,
        child: _SheetScrollBody(
          child: RadioGroup<T>(
            groupValue: initial,
            onChanged: (value) {
              if (value == null) return;
              Navigator.pop(ctx, value);
            },
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: values.map((v) {
                return RadioListTile<T>(
                  value: v.$2,
                  title: Text(v.$1),
                );
              }).toList(),
            ),
          ),
        ),
      ),
    );
  }

  /// 异步单选列表：选中后 sheet 不关闭，切换为 spinner，等待 [onSelect] 完成。
  ///
  /// [onSelect] 抛异常则显示错误 + 重试/取消按钮。
  ///
  /// **dismiss 行为**：默认允许点击遮罩/下滑/系统返回键在**任意阶段**关闭
  /// sheet，包括 loading 态。业务层应自行处理 [onSelect] 的取消/回滚。
  /// 如确需在 loading 态强制保持，传 [isDismissible] = false、
  /// [enableDrag] = false。
  static Future<T?> singleSelectAsync<T>(
    BuildContext context, {
    String? title,
    required T initial,
    required List<(String label, T value)> values,
    required Future<void> Function(T selected) onSelect,
    String loadingMessage = '正在保存...',
    bool isDismissible = true,
    bool enableDrag = true,
    Color? barrierColor,
  }) {
    return showModalBottomSheet<T>(
      context: context,
      // ★ 必须 useRootNavigator: true(同上)
      useRootNavigator: true,
      isDismissible: isDismissible,
      enableDrag: enableDrag,
      barrierColor: barrierColor ?? Theme.of(context).extension<AuroraColors>()?.barrier,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppShape.sheet)),
      ),
      showDragHandle: false,
      builder: (ctx) => _SingleSelectAsyncSheet<T>(
        title: title,
        initial: initial,
        values: values,
        loadingMessage: loadingMessage,
        onSelect: onSelect,
      ),
    );
  }

  /// 菜单列表。每项带图标 + 标题 + 可选副标题。
  ///
  /// 默认点击遮罩或下滑可关闭。如需强制保持，传 [isDismissible] = false。
  static Future<void> menu(
    BuildContext context, {
    String? title,
    required List<NebulaMenuItem> items,
    bool isDismissible = true,
    Color? barrierColor,
  }) {
    // 菜单项 leading icon 全栈级派生：暗色下走 auroraColors.aurora
    // （与 DetectedModelCard「已加载」chip / character_picker 选中 /
    // friend_request 接受 icon / add_friend 等待验证同源），
    // light 保持 M3 规范 primary。
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final auroraColors = theme.extension<AuroraColors>();
    final isDark = theme.brightness == Brightness.dark;
    final menuIconColor = isDark && auroraColors != null
        ? auroraColors.aurora
        : scheme.primary;
    return showModalBottomSheet(
      context: context,
      // ★ 必须 useRootNavigator: true(同上)
      useRootNavigator: true,
      isDismissible: isDismissible,
      barrierColor: barrierColor ?? auroraColors?.barrier,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppShape.sheet)),
      ),
      showDragHandle: true,
      builder: (ctx) => _SheetScaffold(
        title: title,
        child: _SheetScrollBody(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: items.map((item) {
              return ListTile(
                leading: item.icon != null
                    ? NebulaIcon(item.icon, color: menuIconColor)
                    : null,
                title: Text(item.title),
                subtitle: item.subtitle != null ? Text(item.subtitle!) : null,
                onTap: () {
                  Navigator.pop(ctx);
                  item.onTap();
                },
              );
            }).toList(),
          ),
        ),
      ),
    );
  }

  /// 完全自定义。builder 接收 context 和 close 回调。
  ///
  /// 默认点击遮罩或下滑可关闭。如需强制保持，传 [isDismissible] = false。
  static Future<T?> show<T>({
    required BuildContext context,
    String? title,
    required Widget Function(BuildContext context, VoidCallback close) builder,
    bool isDismissible = true,
    Color? barrierColor,
  }) {
    return showModalBottomSheet<T>(
      context: context,
      // ★ 必须 useRootNavigator: true(同上)
      useRootNavigator: true,
      isScrollControlled: false,
      isDismissible: isDismissible,
      barrierColor: barrierColor ??
          Theme.of(context).extension<AuroraColors>()?.barrier,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppShape.sheet)),
      ),
      showDragHandle: true,
      builder: (ctx) => _SheetScaffold(
        title: title,
        child: builder(ctx, () => Navigator.pop(ctx)),
      ),
    );
  }

  // ── 新增工厂 ──

  /// 表单 Sheet（scroll-controlled，内容超高时可滚动）。
  ///
  /// 与 [show] 的区别：`show` 用 `isScrollControlled: false`，内容被钳制在
  /// 约 9/16 屏高，表单字段较多时会在 `_SheetScaffold` 的 Column 里
  /// `RenderFlex overflowed`。本工厂用 `isScrollControlled: true` +
  /// [SingleChildScrollView] + 最大高度约束，内容超高时滚动而非溢出。
  ///
  /// [builder] 接收 `(context, close)`；[maxHeightFraction] 限制 sheet 最大
  /// 高度（默认 0.9 屏高），避免全屏。
  static Future<T?> form<T>({
    required BuildContext context,
    String? title,
    required Widget Function(BuildContext context, VoidCallback close) builder,
    double maxHeightFraction = 0.9,
    bool isDismissible = true,
    Color? barrierColor,
  }) {
    return showModalBottomSheet<T>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      isDismissible: isDismissible,
      barrierColor: barrierColor ??
          Theme.of(context).extension<AuroraColors>()?.barrier,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppShape.sheet)),
      ),
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height * maxHeightFraction,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (title != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 4, 24, 8),
                  child: Text(
                    title,
                    style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                      color: Theme.of(ctx).colorScheme.onSurface,
                    ),
                  ),
                ),
              Flexible(
                child: SingleChildScrollView(
                  // 让 TextField 光标不被键盘遮挡。
                  padding: const EdgeInsets.only(bottom: 8),
                  child: builder(ctx, () => Navigator.pop(ctx)),
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  /// 搜索面板。顶部固定搜索框 + 底部可定制结果区。
  ///
  /// [searchBuilder] 接收 [TextEditingController]，由调用方构建搜索输入框。
  /// [child] 为结果区 widget，包裹在 [Expanded] 中自动填充剩余高度。
  ///
  /// 纯回调驱动（D-16-03），不绑定搜索 Provider。
  static Future<T?> search<T>({
    required BuildContext context,
    String? title,
    required Widget Function(BuildContext, TextEditingController) searchBuilder,
    required Widget child,
    bool isDismissible = true,
    Color? barrierColor,
  }) {
    final controller = TextEditingController();
    return showModalBottomSheet<T>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      isDismissible: isDismissible,
      barrierColor: barrierColor ?? Theme.of(context).extension<AuroraColors>()?.barrier,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppShape.sheet)),
      ),
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          children: [
            if (title != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 4, 24, 8),
                child: Text(
                  title,
                  style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                    color: Theme.of(ctx).colorScheme.onSurface,
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
              child: searchBuilder(ctx, controller),
            ),
            const SizedBox(height: AppSpacing.sm),
            Expanded(child: child),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  /// 可拖拽半屏面板。覆盖全部拖拽面板场景（D-16-01）。
  ///
  /// 完整保留 _SmartReplySheet 交互三件套：
  /// - GestureDetector 拖拽手柄/标题区 → fling-to-close（64px / 320px/s）
  /// - DraggableScrollableSheet snap（0.5/0.9）+ haptic feedback
  /// - ScrollNotification → header elevation
  ///
  /// [child] 为面板内容区，[bottom] 为底部固定区域（如 AIGC 合规标签），
  /// [actions] 为标题栏右侧操作按钮（如刷新按钮）。
  static Future<T?> draggableHalfPanel<T>({
    required BuildContext context,
    String? title,
    required Widget child,
    bool isDismissible = true,
    Color? barrierColor,
    Widget? bottom,
    List<Widget>? actions,
  }) {
    return showModalBottomSheet<T>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      isDismissible: isDismissible,
      backgroundColor: Colors.transparent,
      barrierColor: barrierColor ?? Theme.of(context).extension<AuroraColors>()?.barrier,
      builder: (ctx) => _DraggableHalfPanel<T>(
        title: title,
        bottom: bottom,
        actions: actions,
        child: child,
      ),
    );
  }
}

/// 菜单项模型。
class NebulaMenuItem {
  final IconData? icon;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;

  const NebulaMenuItem({
    this.icon,
    required this.title,
    this.subtitle,
    required this.onTap,
  });
}

// ─── 异步单选 Sheet ───

enum _AsyncStage { init, loading, error }

class _SingleSelectAsyncSheet<T> extends StatefulWidget {
  final String? title;
  final T initial;
  final List<(String label, T value)> values;
  final String loadingMessage;
  final Future<void> Function(T selected) onSelect;

  const _SingleSelectAsyncSheet({
    this.title,
    required this.initial,
    required this.values,
    required this.loadingMessage,
    required this.onSelect,
  });

  @override
  State<_SingleSelectAsyncSheet<T>> createState() =>
      _SingleSelectAsyncSheetState<T>();
}

class _SingleSelectAsyncSheetState<T>
    extends State<_SingleSelectAsyncSheet<T>> {
  _AsyncStage _stage = _AsyncStage.init;
  String? _errorText;
  bool _isMounted = true;
  T? _selectedValue;

  @override
  void dispose() {
    _isMounted = false;
    super.dispose();
  }

  Future<void> _handleSelect(T value) async {
    if (!_isMounted) return;
    setState(() {
      _stage = _AsyncStage.loading;
      _errorText = null;
      _selectedValue = value;
    });

    try {
      await widget.onSelect(value);
      if (!_isMounted) return;
      if (mounted) Navigator.of(context).pop(value);
    } catch (e) {
      if (!_isMounted) return;
      setState(() {
        _stage = _AsyncStage.error;
        _errorText = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.title != null) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(
              AppSpacing.xl,
              AppSpacing.xl,
              AppSpacing.xl,
              AppSpacing.md,
            ),
              child: Text(
                widget.title!,
                style: theme.textTheme.titleMedium?.copyWith(
                  color: theme.colorScheme.onSurface,
                ),
              ),
            ),
          ],
          _buildBody(theme),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  Widget _buildBody(ThemeData theme) {
    // 加载过渡类全栈级派生：暗色下走 auroraColors.aurora（与 LoadingBarrier /
    // OperationSpinner / RefreshButton 加载过渡模式一致），light 保持 M3 规范 primary。
    final auroraColors = theme.extension<AuroraColors>();
    final isDark = theme.brightness == Brightness.dark;
    final spinnerColor = isDark && auroraColors != null
        ? auroraColors.aurora
        : theme.colorScheme.primary;
    switch (_stage) {
      case _AsyncStage.init:
        return _SheetScrollBody(
          child: RadioGroup<T>(
            groupValue: widget.initial,
            onChanged: (value) {
              if (value == null) return;
              _selectedValue = value;
              _handleSelect(value);
            },
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: widget.values.map((v) {
                return RadioListTile<T>(
                  value: v.$2,
                  title: Text(v.$1),
                );
              }).toList(),
            ),
          ),
        );
      case _AsyncStage.loading:
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 28,
                height: 28,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  color: spinnerColor,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                widget.loadingMessage,
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: theme.colorScheme.onSurface,
                ),
              ),
            ],
          ),
        );
      case _AsyncStage.error:
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _errorText ?? '未知错误',
                style: TextStyle(color: theme.colorScheme.error),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('取消'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: () {
                      final selected = _selectedValue;
                      if (selected != null) {
                        _handleSelect(selected as T);
                      }
                    },
                    child: const Text('重试'),
                  ),
                ],
              ),
            ],
          ),
        );
    }
  }
}

// ─── 内部骨架 ───

/// sheet 列表体的标准化外壳：空间足够时按内容高度排布，空间不足时内部滚动。
///
/// [_SheetScaffold] / 异步单选 sheet 的 Column 都是 `mainAxisSize.min`，在
/// `showModalBottomSheet` 的 9/16 屏高上限下，项数较多（如 4 项主题色 + 标题）
/// 或横屏 / 分屏矮视口时会触发 RenderFlex overflow。用 [Flexible]（loose）+
/// [SingleChildScrollView] 让列表体在受限高度内滚动；高度够时布局与直接放
/// Column 完全一致（不引入额外留白）。
class _SheetScrollBody extends StatelessWidget {
  final Widget child;

  const _SheetScrollBody({required this.child});

  @override
  Widget build(BuildContext context) {
    return Flexible(
      child: SingleChildScrollView(child: child),
    );
  }
}

class _SheetScaffold extends StatelessWidget {
  final String? title;
  final Widget child;

  const _SheetScaffold({this.title, required this.child});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null) ...[
            // M3: 标题与上方间距 16dp (showDragHandle 自带 12dp, 再加 4dp 凑齐)
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 4, 24, 8),
              child: Text(
                title!,
                style: theme.textTheme.titleMedium?.copyWith(
                  color: theme.colorScheme.onSurface,
                ),
              ),
            ),
          ],
          child,
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}

// ─── 可拖拽半屏面板 ───

class _DraggableHalfPanel<T> extends StatefulWidget {
  final String? title;
  final Widget child;
  final Widget? bottom;
  final List<Widget>? actions;

  const _DraggableHalfPanel({
    this.title,
    required this.child,
    this.bottom,
    this.actions,
  });

  @override
  State<_DraggableHalfPanel<T>> createState() => _DraggableHalfPanelState<T>();
}

class _DraggableHalfPanelState<T> extends State<_DraggableHalfPanel<T>> {
  /// 记录上一帧吸附比例，用于跨档位触觉反馈（去抖）。
  double _lastExtent = 0.5;

  /// 内容已滚动：标题栏浮现细分隔线。
  bool _headerElevated = false;

  void _onScrollableNotify(DraggableScrollableNotification n) {
    if ((_lastExtent - n.extent).abs() > 0.18) {
      HapticFeedback.selectionClick();
      _lastExtent = n.extent;
    }
  }

  bool _onContentScroll(ScrollNotification n) {
    final elevate = n.metrics.pixels > 4;
    if (elevate != _headerElevated) {
      setState(() => _headerElevated = elevate);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final textTheme = theme.textTheme;
    final disableAnimations = MediaQuery.of(context).disableAnimations;
    final snapDuration = disableAnimations
        ? Duration.zero
        : const Duration(milliseconds: 300);

    return NotificationListener<DraggableScrollableNotification>(
      onNotification: (n) {
        _onScrollableNotify(n);
        return false;
      },
      child: DraggableScrollableSheet(
        initialChildSize: 0.5,
        minChildSize: 0.35,
        maxChildSize: 0.92,
        snap: true,
        snapSizes: const [0.5, 0.9],
        snapAnimationDuration: snapDuration,
        expand: false,
        builder: (ctx, _) => Container(
          decoration: BoxDecoration(
            // 面板底色走 Scaffold 背景 @ 95% alpha，与 dialogTheme /
            // bottomSheetTheme / drawerTheme 同源（见 AppTheme），保留微弱透出
            // 让背景层极光光晕在面板边缘外圈可见，避免"扁平灰 mask"观感；
            // light 模式回落 stock M3 scheme.surface。
            color: isDark
                ? theme.scaffoldBackgroundColor.withValues(alpha: 0.95)
                : scheme.surface,
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(AppShape.sheet),
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 拖拽手柄（仅视觉，拖拽手势由下方 DraggableScrollableSheet
                // 通过内容区 SingleChildScrollView 接管，确保面板跟手拖动）。
                // 移除 GestureDetector 避免手势拦截（UAT-4.3）。
                Semantics(
                  label: '拖拽调整面板大小',
                  child: Column(
                    children: [
                      // 顶部拖拽手柄（胶囊 bar）
                      Center(
                        child: Container(
                          key: const Key('sheet_handle'),
                          margin: const EdgeInsets.only(
                            top: AppSpacing.sm,
                            bottom: AppSpacing.xs,
                          ),
                          width: 36,
                          height: 4,
                          decoration: BoxDecoration(
                            color: scheme.onSurfaceVariant
                                .withValues(alpha: 0.35),
                            borderRadius:
                                BorderRadius.circular(AppSpacing.radiusXs),
                          ),
                        ),
                      ),
                      // 标题栏：标题 + 右侧操作按钮；滚动后浮现分隔线
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        decoration: BoxDecoration(
                          border: _headerElevated
                              ? Border(
                                  bottom: BorderSide(
                                    color: scheme.outlineVariant
                                        .withValues(alpha: 0.6),
                                  ),
                                )
                              : null,
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.md,
                          vertical: AppSpacing.xs,
                        ),
                        child: Row(
                          children: [
                            if (widget.title != null)
                              Expanded(
                                child: Text(
                                  widget.title!,
                                  style: textTheme.titleMedium?.copyWith(
                                    color: scheme.onSurface,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            if (widget.actions != null)
                              ...widget.actions!,
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                // 内容区 — 提供**有界高度**（由 DraggableScrollableSheet 的 extent 决定），
                // child 需自行用 `Expanded` + 滚动组件布局「固定头 + 滚动体 + 固定尾」。
                //
                // 铁律：切勿在此再包 SingleChildScrollView。SCSV 会把高度变无限，使 child
                // 内的 `Expanded` / `Column(mainAxisSize: max)` 抛 unbounded 约束断言
                // （见 smart_reply_panel 历史崩溃）。child 溢出滚动由 child 自身用
                // SingleChildScrollView / ListView 负责（参考 character_picker）。
                Expanded(
                  child: NotificationListener<ScrollNotification>(
                    onNotification: _onContentScroll,
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 560),
                        child: widget.child,
                      ),  // ConstrainedBox
                    ),  // Center
                  ),  // NotificationListener
                ),
                // 底部固定区域
                if (widget.bottom != null) ...[
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    decoration: BoxDecoration(
                      border: _headerElevated
                          ? Border(
                              top: BorderSide(
                                color: scheme.outlineVariant
                                    .withValues(alpha: 0.6),
                              ),
                            )
                          : null,
                    ),
                    child: widget.bottom,
                  ),
                ],
                SizedBox(height: MediaQuery.of(context).padding.bottom),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
