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
