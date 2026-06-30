import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// 输入栏组件。
class ChatInputBar extends StatefulWidget {
  final Function(String) onSend;

  const ChatInputBar({super.key, required this.onSend});

  @override
  State<ChatInputBar> createState() => _ChatInputBarState();
}

class _ChatInputBarState extends State<ChatInputBar> {
  final _controller = TextEditingController();
  bool _hasText = false;
  bool _isSending = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onSend() {
    final text = _controller.text.trim();
    if (text.isEmpty || _isSending) return;
    _isSending = true;
    widget.onSend(text);
    HapticFeedback.lightImpact();
    _controller.clear();
    setState(() {
      _hasText = false;
      _isSending = false;
    });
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
      padding: EdgeInsets.only(left: 12, right: 8, top: 8, bottom: bottom + 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Container(
              constraints: const BoxConstraints(maxHeight: 120),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(24),
              ),
              child: TextField(
                controller: _controller,
                maxLines: 5,
                minLines: 1,
                textInputAction: TextInputAction.newline,
                style: TextStyle(fontSize: 15, color: scheme.onSurface),
                decoration: InputDecoration(
                  hintText: '输入消息...',
                  hintStyle: TextStyle(color: scheme.onSurfaceVariant),
                  border: InputBorder.none,
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                ),
                onChanged: (v) => setState(() => _hasText = v.trim().isNotEmpty),
                onSubmitted: (_) => _onSend(),
              ),
            ),
          ),
          const SizedBox(width: 4),
          Container(
            width: 40,
            height: 40,
            margin: const EdgeInsets.only(bottom: 2),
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
            ),
          ),
        ],
      ),
    );
  }
}
