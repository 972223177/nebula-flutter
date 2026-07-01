import 'package:flutter/material.dart';

/// 通用弹窗组件 — 全局统一 M3 视觉与交互规范。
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
  static Future<bool> confirm(
    BuildContext context, {
    required String title,
    required String message,
    String confirmText = '确定',
    String cancelText = '取消',
  }) async {
    final result = await showDialog<bool>(
      context: context,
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
  static Future<bool> destructive(
    BuildContext context, {
    required String title,
    required String message,
    String confirmText = '确定',
    String cancelText = '取消',
  }) async {
    final result = await showDialog<bool>(
      context: context,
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
  static Future<String?> input(
    BuildContext context, {
    required String title,
    String? initial,
    String hint = '',
    String confirmText = '确定',
    String cancelText = '取消',
    String? labelText,
  }) {
    final controller = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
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

  // ── 通用入口 ──

  /// 完全自定义弹窗。`contentSlot` 控制 content 区域内容，
  /// `actionSlot` 控制底部按钮区域（覆盖默认取消/确认）。
  /// 返回 `true` 表示确认，`false` 表示取消。
  static Future<bool> show(
    BuildContext context, {
    required String title,
    String? message,
    String confirmText = '确定',
    String cancelText = '取消',
    NebulaDialogStyle confirmStyle = NebulaDialogStyle.primary,
    Widget Function(BuildContext)? contentSlot,
    Widget Function(BuildContext, VoidCallback onConfirm)? actionSlot,
  }) async {
    final result = await showDialog<bool>(
      context: context,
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

    return AlertDialog(
      // M3: 28dp 圆角 (shape.corner.extraLarge)
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(28),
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
                  backgroundColor: confirmStyle == NebulaDialogStyle.destructive
                      ? theme.colorScheme.error
                      : null,
                  foregroundColor: confirmStyle == NebulaDialogStyle.destructive
                      ? theme.colorScheme.onError
                      : null,
                ),
                child: Text(confirmText),
              ),
            ],
    );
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
    return AlertDialog(
      // M3: 28dp 圆角
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(28),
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
    );
  }
}
