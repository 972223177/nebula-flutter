import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../theme/app_spacing.dart';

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
  }) async {
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: barrierDismissible,
      builder: (_) => _NebulaAlertDialog(
        title: title,
        message: message,
        confirmText: confirmText,
        cancelText: cancelText,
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
  }) async {
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: barrierDismissible,
      builder: (_) => _NebulaAlertDialog(
        title: title,
        message: message,
        confirmText: confirmText,
        cancelText: cancelText,
        confirmStyle: NebulaDialogStyle.destructive,
      ),
    );
    return result ?? false;
  }

  /// 单行输入弹窗。返回用户输入文本，取消返回 `null`。
  ///
  /// 默认点击遮罩或系统返回键可关闭。如需强制保持，传
  /// [barrierDismissible] = false。
  static Future<String?> input(
    BuildContext context, {
    required String title,
    String? initial,
    String hint = '',
    String confirmText = '确定',
    String cancelText = '取消',
    String? labelText,
    bool barrierDismissible = true,
  }) {
    final controller = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      barrierDismissible: barrierDismissible,
      builder: (ctx) => _NebulaInputDialog(
        title: title,
        controller: controller,
        hint: hint,
        confirmText: confirmText,
        cancelText: cancelText,
        labelText: labelText,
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
  }) async {
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: barrierDismissible,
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
  }) async {
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: barrierDismissible,
      builder: (_) => _NebulaAlertDialog(
        title: title,
        message: message,
        confirmText: confirmText,
        cancelText: cancelText,
        confirmStyle: confirmStyle,
        contentSlot: contentSlot,
        actionSlot: actionSlot,
      ),
    );
    return result ?? false;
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

  const _NebulaAlertDialog({
    required this.title,
    this.message,
    required this.confirmText,
    required this.cancelText,
    this.confirmStyle = NebulaDialogStyle.primary,
    this.contentSlot,
    this.actionSlot,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Animate(
      effects: _dialogEffects,
      child: AlertDialog(
        // M3: 28dp 圆角 (shape.corner.extraLarge)
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusXl),
        ),
        // M3: 容器内边距 24dp
        insetPadding: const EdgeInsets.symmetric(horizontal: 40, vertical: 24),
        titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
        contentPadding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        // M3: actions 与 content 间距 24dp, 按钮间 8dp
        actionsPadding: const EdgeInsets.fromLTRB(8, 0, 24, 24),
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
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  style: TextButton.styleFrom(
                    // M3: 按钮高度 40dp, 形状为 full-round (text button 默认)
                    minimumSize: const Size(64, 40),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: Text(cancelText),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(64, 40),
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    // M3: 破坏性操作使用 error 色
                    backgroundColor:
                        confirmStyle == NebulaDialogStyle.destructive
                            ? theme.colorScheme.error
                            : null,
                    foregroundColor:
                        confirmStyle == NebulaDialogStyle.destructive
                            ? theme.colorScheme.onError
                            : null,
                  ),
                  child: Text(confirmText),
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

  const _NebulaInputDialog({
    required this.title,
    required this.controller,
    required this.hint,
    required this.confirmText,
    required this.cancelText,
    this.labelText,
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
          decoration: InputDecoration(
            labelText: labelText ?? hint,
            hintText: hint.isNotEmpty ? hint : null,
            border: const OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            style: TextButton.styleFrom(
              minimumSize: const Size(64, 40),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(cancelText),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            style: FilledButton.styleFrom(
              minimumSize: const Size(64, 40),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(confirmText),
          ),
        ],
      ),
    );
  }
}
