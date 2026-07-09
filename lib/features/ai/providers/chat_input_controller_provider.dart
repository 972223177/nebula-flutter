import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 提升的输入框控制器（方案 A）：ChatInputBar 消费，SmartReplyBar ActionChip 经此写入。
///
/// 替代 `GlobalKey<ChatInputBarState>` 跨层访问（CODEBUDDY 禁用清单）。
/// 由 ChatPage 注入到 ChatInputBar，ActionChip 点击时经
/// `ref.read(chatInputControllerProvider).text = candidate.text` 写入，
/// 焦点置输入栏，由用户人工点发送后才发出。
final chatInputControllerProvider = Provider<TextEditingController>((ref) {
  final c = TextEditingController();
  ref.onDispose(c.dispose);
  return c;
});
