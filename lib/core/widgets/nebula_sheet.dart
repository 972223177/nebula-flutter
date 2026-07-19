import 'package:flutter/material.dart';

import '../theme/app_shape.dart';
import '../theme/app_spacing.dart';
import 'nebula_icon.dart';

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
  }) {
    return showModalBottomSheet<T>(
      context: context,
      // ★ 必须 useRootNavigator: true。GoRouter 17.x 嵌套 Navigator 架构下,
      // 默认 false 会让 sheet push 到当前 Navigator(嵌套),rootNavigator
      // 和 GoRouter.canPop() 都感知不到,系统返回键会绕过 sheet 走退出分支
      // (Android 16 上表现:直接退到桌面)。详见 docs/dialog-dismiss-policy.md。
      useRootNavigator: true,
      isDismissible: isDismissible,
      // M3: 底部弹窗形状 topLeft/topRight 28dp 圆角，bottom 平直
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppShape.sheet)),
      ),
      // M3: 关闭拖拽手柄后默认与顶部 title 的距离 = 16dp
      showDragHandle: true,
      builder: (ctx) => _SheetScaffold(
        title: title,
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
  }) {
    return showModalBottomSheet<T>(
      context: context,
      // ★ 必须 useRootNavigator: true(同上)
      useRootNavigator: true,
      isDismissible: isDismissible,
      enableDrag: enableDrag,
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
  }) {
    return showModalBottomSheet(
      context: context,
      // ★ 必须 useRootNavigator: true(同上)
      useRootNavigator: true,
      isDismissible: isDismissible,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppShape.sheet)),
      ),
      showDragHandle: true,
      builder: (ctx) => _SheetScaffold(
        title: title,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: items.map((item) {
            return ListTile(
              leading: item.icon != null
                  ? NebulaIcon(item.icon, color: Theme.of(context).colorScheme.primary)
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
  }) {
    return showModalBottomSheet<T>(
      context: context,
      // ★ 必须 useRootNavigator: true(同上)
      useRootNavigator: true,
      isDismissible: isDismissible,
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
    switch (_stage) {
      case _AsyncStage.init:
        return RadioGroup<T>(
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
                  color: theme.colorScheme.primary,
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
