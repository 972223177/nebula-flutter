import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 提升的输入框控制器（方案 A）：ChatInputBar 消费，SmartReplyBar ActionChip 经此写入。
///
/// 替代 `GlobalKey<ChatInputBarState>` 跨层访问（CODEBUDDY 禁用清单）。
/// 由 ChatPage 注入到 ChatInputBar，ActionChip 点击时经
/// `ref.read(chatInputControllerProvider(convId)).text = candidate.text` 写入，
/// 焦点置输入栏，由用户人工点发送后才发出。
///
/// **P0-2 修复（跨会话草稿串号 + 不积压内存）**：改为
/// [Provider.family.autoDispose] 按 `conversationId` 隔离。
///
/// - 隔离：全局单例会因切换会话导致草稿互相污染；family 下每个会话持有独立
///   控制器，互不串号。
/// - 退出即清：使用 [autoDispose]，会话页销毁（pop）时监听移除，provider 立刻
///   释放并由 `onDispose` 销毁 [TextEditingController]，草稿不残留、不积压内存。
///   再次进入该会话会创建全新的空控制器，不会恢复上次未发草稿。
final chatInputControllerProvider =
    Provider.family.autoDispose<TextEditingController, String>(
        (ref, conversationId) {
  final c = TextEditingController();
  ref.onDispose(c.dispose);
  return c;
});

/// 提升的输入框焦点节点（方案 A 续）：配合 [chatInputControllerProvider]，
/// 让 AI 半屏面板的「去输入」按钮在关闭面板后把焦点交回聊天输入框、
/// 弹出键盘，用户直接打字（消除「在面板内输入」的误会）。
///
/// 由 ChatPage 注入 ChatInputBar；面板「去输入」经
/// `container.read(chatInputFocusProvider(convId)).requestFocus()` 重新聚焦。
/// 同样按 `conversationId` 隔离 + autoDispose，与控制器同生命周期形态。
final chatInputFocusProvider =
    Provider.family.autoDispose<FocusNode, String>((ref, conversationId) {
  final node = FocusNode(debugLabel: 'chatInput:$conversationId');
  ref.onDispose(node.dispose);
  return node;
});
