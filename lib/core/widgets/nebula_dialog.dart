import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';

import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';

/// 通用弹窗组件 — 全局统一 M3 视觉与交互规范。
///
/// ## Dismiss 行为约定（项目级，详见 docs/dialog-dismiss-policy.md）
///
/// 所有 helper 入口默认允许点击遮罩或系统返回键关闭,无差别支持各阶段
/// dismiss（包括 async 弹窗的 loading 态）。
///
/// - 普通入口：`barrierDismissible` 默认 `true`。
/// - Async 入口（`confirmAsync`）：**loading 态也允许 dismiss**,业务层不
///   应假设 onConfirm 一定会"运行到底";若需在 loading 态强制保持,
///   显式传 `barrierDismissible: false`。
/// - 项目当前**没有**必须强制阻断用户交互的场景（2026-07 评审结论）;
///   后续如出现新场景,由使用处显式覆盖默认值。
///
/// ## 快捷工厂
/// ```dart
/// // 普通确认
/// final ok = await NebulaDialog.confirm(context, title: '删除', message: '...');
///
/// // 破坏性操作（红色确认按钮）
/// final ok = await NebulaDialog.destructive(context, title: '退出群聊', message: '...');
///
/// // 输入框
/// final text = await NebulaDialog.input(context, title: '编辑群名称', initial: name);
/// ```
///
/// ## 完全自定义
/// ```dart
/// NebulaDialog.show(
///   context,
///   title: '标题',
///   message: '正文',
///   confirmText: '确认',
///   confirmStyle: NebulaDialogStyle.destructive, // 红色按钮
///   contentSlot: (_) => MyCustomWidget(),         // 替换 content 区域
/// );
/// ```
class NebulaDialog {
  NebulaDialog._();

  // ── 工厂 ──

  /// 普通确认弹窗。返回 `true` 表示用户点击了确认。
  ///
  /// 默认点击遮罩或系统返回键可关闭。如需强制保持，传
  /// [barrierDismissible] = false（业务自行处理关闭路径）。
  static Future<bool> confirm(
    BuildContext context, {
    required String title,
    required String message,
    String confirmText = '确定',
    String cancelText = '取消',
    bool barrierDismissible = true,
    Color? barrierColor,
    bool hideCancel = false,
    NebulaDialogStyle confirmStyle = NebulaDialogStyle.primary,
    Widget Function(BuildContext)? contentSlot,
    Widget Function(BuildContext, VoidCallback onConfirm)? actionSlot,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: barrierDismissible,
      barrierColor: barrierColor ?? Theme.of(context).extension<AuroraColors>()?.barrier,
      builder: (_) => _NebulaAlertDialog(
        title: title,
        message: message,
        confirmText: confirmText,
        cancelText: cancelText,
        confirmStyle: confirmStyle,
        contentSlot: contentSlot,
        actionSlot: actionSlot,
        hideCancel: hideCancel,
      ),
    );
    return result ?? false;
  }

  /// 破坏性操作弹窗（红色确认按钮）。返回 `true` 表示用户点击了确认。
  ///
  /// 默认点击遮罩或系统返回键可关闭。如需强制保持，传
  /// [barrierDismissible] = false。
  static Future<bool> destructive(
    BuildContext context, {
    required String title,
    required String message,
    String confirmText = '确定',
    String cancelText = '取消',
    bool barrierDismissible = true,
    Color? barrierColor,
    bool hideCancel = false,
    Widget Function(BuildContext)? contentSlot,
    Widget Function(BuildContext, VoidCallback onConfirm)? actionSlot,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: barrierDismissible,
      barrierColor: barrierColor ?? Theme.of(context).extension<AuroraColors>()?.barrier,
      builder: (_) => _NebulaAlertDialog(
        title: title,
        message: message,
        confirmText: confirmText,
        cancelText: cancelText,
        confirmStyle: NebulaDialogStyle.destructive,
        contentSlot: contentSlot,
        actionSlot: actionSlot,
        hideCancel: hideCancel,
      ),
    );
    return result ?? false;
  }

  /// 单行/多行输入弹窗。返回用户输入文本，取消返回 `null`。
  ///
  /// 默认点击遮罩或系统返回键可关闭。如需强制保持，传
  /// [barrierDismissible] = false。
  ///
  /// [maxLines] 为 `null` 时等同单行（兼容现有行为）；>1 为多行输入。
  static Future<String?> input(
    BuildContext context, {
    required String title,
    String? initial,
    String hint = '',
    String confirmText = '确定',
    String cancelText = '取消',
    String? labelText,
    bool barrierDismissible = true,
    Color? barrierColor,
    int? maxLines,
  }) {
    final controller = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      barrierDismissible: barrierDismissible,
      barrierColor: barrierColor ?? Theme.of(context).extension<AuroraColors>()?.barrier,
      builder: (ctx) => _NebulaInputDialog(
        title: title,
        controller: controller,
        hint: hint,
        confirmText: confirmText,
        cancelText: cancelText,
        labelText: labelText,
        maxLines: maxLines,
      ),
    );
  }

  // ── 异步确认 ──

  /// 异步确认弹窗：确认后按钮区切换为 spinner，等待 [onConfirm] 完成。
  ///
  /// [onConfirm] 返回 `true` 则弹窗关闭并返回 `true`；
  /// 抛异常则 actions 区显示错误 + 重试/取消按钮。
  ///
  /// **dismiss 行为**：默认允许点击遮罩或系统返回键在**任意阶段**关闭弹窗，
  /// 包括 loading 态。业务层应自行处理 [onConfirm] 的取消/回滚，避免业务
  /// 流程与 UI 关闭状态不一致。如确需在 loading 态强制保持，传
  /// [barrierDismissible] = false。
  static Future<bool> confirmAsync(
    BuildContext context, {
    required String title,
    required String message,
    required Future<bool> Function() onConfirm,
    String loadingMessage = '正在处理...',
    String confirmText = '确定',
    String cancelText = '取消',
    NebulaDialogStyle confirmStyle = NebulaDialogStyle.primary,
    bool barrierDismissible = true,
    Color? barrierColor,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: barrierDismissible,
      barrierColor: barrierColor ?? Theme.of(context).extension<AuroraColors>()?.barrier,
      builder: (_) => _ConfirmAsyncDialog(
        title: title,
        message: message,
        confirmText: confirmText,
        cancelText: cancelText,
        confirmStyle: confirmStyle,
        loadingMessage: loadingMessage,
        onConfirm: onConfirm,
      ),
    );
    return result ?? false;
  }

  // ── 通用入口 ──

  /// 完全自定义弹窗。`contentSlot` 控制 content 区域内容，
  /// `actionSlot` 控制底部按钮区域（覆盖默认取消/确认）。
  /// 返回 `true` 表示确认，`false` 表示取消。
  ///
  /// 默认点击遮罩或系统返回键可关闭。如需强制保持，传
  /// [barrierDismissible] = false。
  static Future<bool> show(
    BuildContext context, {
    required String title,
    String? message,
    String confirmText = '确定',
    String cancelText = '取消',
    NebulaDialogStyle confirmStyle = NebulaDialogStyle.primary,
    Widget Function(BuildContext)? contentSlot,
    Widget Function(BuildContext, VoidCallback onConfirm)? actionSlot,
    bool barrierDismissible = true,
    Color? barrierColor,
    bool hideCancel = false,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: barrierDismissible,
      barrierColor: barrierColor ?? Theme.of(context).extension<AuroraColors>()?.barrier,
      builder: (_) => _NebulaAlertDialog(
        title: title,
        message: message,
        confirmText: confirmText,
        cancelText: cancelText,
        confirmStyle: confirmStyle,
        contentSlot: contentSlot,
        actionSlot: actionSlot,
        hideCancel: hideCancel,
      ),
    );
    return result ?? false;
  }

  // ── 选择列表 ──

  /// 单选列表弹窗。点击选项即选中并关闭，返回选中值，取消返回 `null`。
  ///
  /// 使用 [RadioListTile] 布局，适合需要强注意力的选择场景（居中 Dialog）。
  static Future<T?> list<T>(
    BuildContext context, {
    required String title,
    required List<(String label, T value)> items,
    T? initial,
    required void Function(T selected) onSelected,
    bool barrierDismissible = true,
    Color? barrierColor,
  }) {
    return showDialog<T>(
      context: context,
      barrierDismissible: barrierDismissible,
      barrierColor: barrierColor ?? Theme.of(context).extension<AuroraColors>()?.barrier,
      builder: (_) => _ListDialog<T>(
        title: title,
        items: items,
        initial: initial,
        onSelected: onSelected,
      ),
    );
  }

  /// 多选列表弹窗。勾选后点击确认按钮返回选中列表，取消返回 `null`。
  ///
  /// 使用 [CheckboxListTile] 布局，确认按钮才关闭。
  static Future<List<T>?> listMulti<T>(
    BuildContext context, {
    required String title,
    required List<(String label, T value)> items,
    List<T>? initial,
    required void Function(List<T> selected) onConfirm,
    String confirmText = '确定',
    String cancelText = '取消',
    bool barrierDismissible = true,
    Color? barrierColor,
    NebulaDialogStyle confirmStyle = NebulaDialogStyle.primary,
  }) {
    return showDialog<List<T>>(
      context: context,
      barrierDismissible: barrierDismissible,
      barrierColor: barrierColor ?? Theme.of(context).extension<AuroraColors>()?.barrier,
      builder: (_) => _ListMultiDialog<T>(
        title: title,
        items: items,
        initial: initial ?? [],
        onConfirm: onConfirm,
        confirmText: confirmText,
        cancelText: cancelText,
        confirmStyle: confirmStyle,
      ),
    );
  }
}

/// 确认按钮样式。
enum NebulaDialogStyle { primary, destructive }

/// Dialog 统一进入动效（fade + 轻微 scale）。
const List<Effect<dynamic>> _dialogEffects = <Effect<dynamic>>[
  FadeEffect(duration: Duration(milliseconds: 200)),
  ScaleEffect(begin: Offset(0.94, 0.94), curve: Curves.easeOutCubic),
];

// ─── 内部实现 ───

class _NebulaAlertDialog extends StatelessWidget {
  final String title;
  final String? message;
  final String confirmText;
  final String cancelText;
  final NebulaDialogStyle confirmStyle;
  final Widget Function(BuildContext)? contentSlot;
  final Widget Function(BuildContext, VoidCallback onConfirm)? actionSlot;
  final bool hideCancel;

  const _NebulaAlertDialog({
    required this.title,
    this.message,
    required this.confirmText,
    required this.cancelText,
    this.confirmStyle = NebulaDialogStyle.primary,
    this.contentSlot,
    this.actionSlot,
    this.hideCancel = false,
  });

  @override
  Widget build(BuildContext context) {
    return Animate(
      effects: _dialogEffects,
      child: AlertDialog(
        // M3: 28dp 圆角 (shape.corner.extraLarge)
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusXl),
        ),
        // M3: 容器内边距 24dp（来自 AppSpacing.alertDialog* token）
        insetPadding: AppSpacing.alertDialogInset,
        titlePadding: AppSpacing.alertDialogTitle,
        contentPadding: AppSpacing.alertDialogContent,
        // M3: actions 与 content 间距 24dp, 按钮间 8dp
        actionsPadding: AppSpacing.alertDialogActions,
        buttonPadding: const EdgeInsets.symmetric(horizontal: 12),
        actionsOverflowDirection: VerticalDirection.up,
        actionsOverflowAlignment: OverflowBarAlignment.end,
        title: Text(title),
        content: contentSlot != null
            ? contentSlot!(context)
            : (message != null ? Text(message!) : null),
        actions: actionSlot != null
            ? [actionSlot!(context, () => Navigator.pop(context, true))]
            : [
                if (!hideCancel)
                  _DialogActions.cancel(
                    context,
                    text: cancelText,
                    onPressed: () => Navigator.pop(context, false),
                  ),
                _DialogActions.confirm(
                  context,
                  text: confirmText,
                  onPressed: () => Navigator.pop(context, true),
                  style: confirmStyle,
                ),
              ],
      ),
    );
  }
}

// ─── 异步确认弹窗 ───

enum _AsyncStage { init, loading, error }

class _ConfirmAsyncDialog extends StatefulWidget {
  final String title;
  final String message;
  final String confirmText;
  final String cancelText;
  final NebulaDialogStyle confirmStyle;
  final String loadingMessage;
  final Future<bool> Function() onConfirm;

  const _ConfirmAsyncDialog({
    required this.title,
    required this.message,
    required this.confirmText,
    required this.cancelText,
    required this.confirmStyle,
    required this.loadingMessage,
    required this.onConfirm,
  });

  @override
  State<_ConfirmAsyncDialog> createState() => _ConfirmAsyncDialogState();
}

class _ConfirmAsyncDialogState extends State<_ConfirmAsyncDialog> {
  _AsyncStage _stage = _AsyncStage.init;
  String? _errorText;
  bool _isMounted = true;

  @override
  void dispose() {
    _isMounted = false;
    super.dispose();
  }

  Future<void> _startAction() async {
    if (!_isMounted) return;
    setState(() {
      _stage = _AsyncStage.loading;
      _errorText = null;
    });

    try {
      final success = await widget.onConfirm();
      if (!_isMounted) return;
      if (mounted) Navigator.of(context).pop(success);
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

    return Animate(
      effects: _dialogEffects,
      child: AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusXl),
        ),
        insetPadding:
            const EdgeInsets.symmetric(horizontal: 40, vertical: 24),
        titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
        contentPadding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        actionsPadding: const EdgeInsets.fromLTRB(8, 0, 24, 24),
        buttonPadding: const EdgeInsets.symmetric(horizontal: 12),
        actionsOverflowDirection: VerticalDirection.up,
        actionsOverflowAlignment: OverflowBarAlignment.end,
        title: Text(widget.title),
        content: _buildContent(theme),
        actions: _buildActions(theme),
      ),
    );
  }

  Widget _buildContent(ThemeData theme) {
    // theme 用于 loading 态 spinner 颜色
    switch (_stage) {
      case _AsyncStage.init:
        return Text(widget.message);
      case _AsyncStage.loading:
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: widget.confirmStyle == NebulaDialogStyle.destructive
                    ? theme.colorScheme.error
                    : theme.colorScheme.primary,
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Text(
                widget.loadingMessage,
                style: theme.textTheme.bodyMedium,
              ),
            ),
          ],
        );
      case _AsyncStage.error:
        return Text(
          _errorText ?? '未知错误',
          style: TextStyle(color: theme.colorScheme.error),
        );
    }
  }

  List<Widget> _buildActions(ThemeData theme) {
    switch (_stage) {
      case _AsyncStage.init:
        return [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            style: TextButton.styleFrom(
              minimumSize: const Size(64, 40),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(widget.cancelText),
          ),
          FilledButton(
            onPressed: _startAction,
            style: FilledButton.styleFrom(
              minimumSize: const Size(64, 40),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              backgroundColor:
                  widget.confirmStyle == NebulaDialogStyle.destructive
                      ? theme.colorScheme.error
                      : null,
              foregroundColor:
                  widget.confirmStyle == NebulaDialogStyle.destructive
                      ? theme.colorScheme.onError
                      : null,
            ),
            child: Text(widget.confirmText),
          ),
        ];
      case _AsyncStage.loading:
        // 空 actions — loading 态无按钮
        return const [SizedBox.shrink()];
      case _AsyncStage.error:
        return [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            style: TextButton.styleFrom(
              minimumSize: const Size(64, 40),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(widget.cancelText),
          ),
          FilledButton(
            onPressed: _startAction,
            style: FilledButton.styleFrom(
              minimumSize: const Size(64, 40),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: const Text('重试'),
          ),
        ];
    }
  }
}

class _NebulaInputDialog extends StatelessWidget {
  final String title;
  final TextEditingController controller;
  final String hint;
  final String confirmText;
  final String cancelText;
  final String? labelText;
  final int? maxLines;

  const _NebulaInputDialog({
    required this.title,
    required this.controller,
    required this.hint,
    required this.confirmText,
    required this.cancelText,
    this.labelText,
    this.maxLines,
  });

  @override
  Widget build(BuildContext context) {
    return Animate(
      effects: _dialogEffects,
      child: AlertDialog(
        // M3: 28dp 圆角
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusXl),
        ),
        insetPadding: const EdgeInsets.symmetric(horizontal: 40, vertical: 24),
        titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
        contentPadding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        actionsPadding: const EdgeInsets.fromLTRB(8, 0, 24, 24),
        buttonPadding: const EdgeInsets.symmetric(horizontal: 12),
        actionsOverflowDirection: VerticalDirection.up,
        actionsOverflowAlignment: OverflowBarAlignment.end,
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLines: maxLines,
          decoration: InputDecoration(
            labelText: labelText ?? hint,
            hintText: hint.isNotEmpty ? hint : null,
            border: const OutlineInputBorder(),
          ),
        ),
        actions: [
          _DialogActions.cancel(
            context,
            text: cancelText,
            onPressed: () => Navigator.pop(context),
          ),
          _DialogActions.confirm(
            context,
            text: confirmText,
            onPressed: () => Navigator.pop(context, controller.text.trim()),
          ),
        ],
      ),
    );
  }
}

// ─── 选择列表弹窗 ───

class _ListDialog<T> extends StatefulWidget {
  final String title;
  final List<(String label, T value)> items;
  final T? initial;
  final void Function(T selected) onSelected;

  const _ListDialog({
    required this.title,
    required this.items,
    this.initial,
    required this.onSelected,
  });

  @override
  State<_ListDialog<T>> createState() => _ListDialogState<T>();
}

class _ListDialogState<T> extends State<_ListDialog<T>> {
  late T? _selected;

  @override
  void initState() {
    super.initState();
    _selected = widget.initial;
  }

  @override
  Widget build(BuildContext context) {
    return Animate(
      effects: _dialogEffects,
      child: AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusXl),
        ),
        insetPadding: AppSpacing.alertDialogInset,
        titlePadding: AppSpacing.alertDialogTitle,
        contentPadding: AppSpacing.alertDialogContent,
        actionsPadding: AppSpacing.alertDialogActions,
        title: Text(widget.title),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 400),
          child: Scrollbar(
            child: SingleChildScrollView(
              child: RadioGroup<T>(
                groupValue: _selected,
                onChanged: (value) {
                  if (value == null) return;
                  setState(() => _selected = value);
                  widget.onSelected(value);
                  Navigator.pop(context, value);
                },
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: widget.items.map((item) {
                    return RadioListTile<T>(
                      value: item.$2,
                      title: Text(item.$1),
                      selected: _selected == item.$2,
                      toggleable: true,
                    );
                  }).toList(),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ListMultiDialog<T> extends StatefulWidget {
  final String title;
  final List<(String label, T value)> items;
  final List<T> initial;
  final void Function(List<T> selected) onConfirm;
  final String confirmText;
  final String cancelText;
  final NebulaDialogStyle confirmStyle;

  const _ListMultiDialog({
    required this.title,
    required this.items,
    required this.initial,
    required this.onConfirm,
    required this.confirmText,
    required this.cancelText,
    required this.confirmStyle,
  });

  @override
  State<_ListMultiDialog<T>> createState() => _ListMultiDialogState<T>();
}

class _ListMultiDialogState<T> extends State<_ListMultiDialog<T>> {
  late List<T> _selectedValues;

  @override
  void initState() {
    super.initState();
    _selectedValues = List<T>.from(widget.initial);
  }

  @override
  Widget build(BuildContext context) {
    return Animate(
      effects: _dialogEffects,
      child: AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusXl),
        ),
        insetPadding: AppSpacing.alertDialogInset,
        titlePadding: AppSpacing.alertDialogTitle,
        contentPadding: AppSpacing.alertDialogContent,
        actionsPadding: AppSpacing.alertDialogActions,
        title: Text(widget.title),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 400),
          child: Scrollbar(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: widget.items.map((item) {
                  final isSelected = _selectedValues.contains(item.$2);
                  return CheckboxListTile(
                    value: isSelected,
                    title: Text(item.$1),
                    selected: isSelected,
                    onChanged: (_) {
                      setState(() {
                        if (isSelected) {
                          _selectedValues.remove(item.$2);
                        } else {
                          _selectedValues.add(item.$2);
                        }
                      });
                    },
                  );
                }).toList(),
              ),
            ),
          ),
        ),
        actions: [
          _DialogActions.cancel(
            context,
            text: widget.cancelText,
            onPressed: () => Navigator.pop<List<T>>(context),
          ),
          _DialogActions.confirm(
            context,
            text: widget.confirmText,
            onPressed: () {
              widget.onConfirm(List<T>.from(_selectedValues));
              Navigator.pop(context, List<T>.from(_selectedValues));
            },
            style: widget.confirmStyle,
          ),
        ],
      ),
    );
  }
}

// ─── 公共按钮样式 helper ───

/// 弹窗动作按钮统一样式（消除 [TextButton] / [FilledButton] 样式重复）。
class _DialogActions {
  static Widget cancel(
    BuildContext context, {
    required String text,
    required VoidCallback onPressed,
  }) =>
      TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          minimumSize: AppSpacing.dialogButtonMinSize,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        child: Text(text),
      );

  static Widget confirm(
    BuildContext context, {
    required String text,
    required VoidCallback onPressed,
    NebulaDialogStyle style = NebulaDialogStyle.primary,
  }) {
    final theme = Theme.of(context);
    return FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        minimumSize: AppSpacing.dialogButtonMinSize,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        backgroundColor: style == NebulaDialogStyle.destructive
            ? theme.colorScheme.error
            : null,
        foregroundColor: style == NebulaDialogStyle.destructive
            ? theme.colorScheme.onError
            : null,
      ),
      child: Text(text),
    );
  }
}
