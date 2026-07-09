import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_spacing.dart';

/// 输入栏组件。
class ChatInputBar extends StatefulWidget {
  final Function(String) onSend;

  /// 外部注入的 [TextEditingController]（可选）。
  ///
  /// 非 null 时复用外部实例（如 [chatInputControllerProvider] 提升的控制器），
  /// dispose 由注入方负责；null 时内部创建并自管生命周期。
  final TextEditingController? controller;

  const ChatInputBar({super.key, required this.onSend, this.controller});

  @override
  State<ChatInputBar> createState() => _ChatInputBarState();
}

class _ChatInputBarState extends State<ChatInputBar> {
  late final TextEditingController _controller;
  bool _ownsController = false;
  bool _hasText = false;

  @override
  void initState() {
    super.initState();
    if (widget.controller != null) {
      _controller = widget.controller!;
      _ownsController = false;
    } else {
      _controller = TextEditingController();
      _ownsController = true;
    }
  }

  @override
  void dispose() {
    if (_ownsController) _controller.dispose();
    super.dispose();
  }

  /// 只读访问内部/外部控制器（供上层经提升 Provider 写入，替代 GlobalKey 跨层）。
  TextEditingController get controller => _controller;

  void _onSend() {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    widget.onSend(text);
    HapticFeedback.lightImpact();
    _controller.clear();
    setState(() => _hasText = false);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bottom = MediaQuery.of(context).padding.bottom;

    return Container(
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      // M3: 输入栏 12dp 左 / 8dp 右 / 8dp 上 / 8dp + 安全区下
      padding: EdgeInsets.only(
        left: AppSpacing.md,
        right: AppSpacing.sm,
        top: AppSpacing.sm,
        bottom: bottom + AppSpacing.sm,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: TextField(
              controller: _controller,
              maxLines: 5,
              minLines: 1,
              textInputAction: TextInputAction.newline,
              style: TextStyle(fontSize: 15, color: scheme.onSurface),
              decoration: InputDecoration(
                hintText: '输入消息...',
                hintStyle: TextStyle(color: scheme.onSurfaceVariant),
                filled: true,
                fillColor: scheme.surfaceContainerHighest,
                // M3: 输入字段 24dp 圆角 (full round for compact chat input)
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppSpacing.xl),
                  borderSide: BorderSide.none,
                ),
                // M3: 16dp 水平 / 12dp 垂直
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.lg,
                  vertical: AppSpacing.md,
                ),
              ),
              onChanged: (v) => setState(() => _hasText = v.trim().isNotEmpty),
              onSubmitted: (_) => _onSend(),
            ),
          ),
          // M3: 输入字段与发送按钮间距 8dp
          AppSpacing.gapSm,
          Container(
            // M3: FAB mini 40dp
            width: AppSpacing.fabMiniSize,
            height: AppSpacing.fabMiniSize,
            margin: const EdgeInsets.only(bottom: AppSpacing.xs),
            decoration: BoxDecoration(
              color: _hasText ? scheme.primary : scheme.surfaceContainerHighest,
              shape: BoxShape.circle,
            ),
            child: IconButton(
              onPressed: _hasText ? _onSend : null,
              icon: Icon(
                Icons.send_rounded,
                size: 18,
                color: _hasText ? scheme.onPrimary : scheme.onSurfaceVariant,
              ),
              padding: EdgeInsets.zero,
            ),
          ),
        ],
      ),
    );
  }
}
