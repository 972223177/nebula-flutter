import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/widgets/nebula_dialog.dart';
import 'package:nebula_flutter/features/ai_assistant/data/models/ai_chat_state.dart';
import 'package:nebula_flutter/features/ai_assistant/providers/ai_assistant_notifier.dart';

/// AI 助手「清空聊天记录」入口。
///
/// 原为 AI 页自带 `NebulaAppBar` 的 action；AI 助手 tab 化后 AppBar 由
/// [HomePage] 按分支提供（单层 Scaffold），故抽为共享 widget 挂在 AI 分支的
/// AppBar 上，行为与原来一致（二次确认 → `clearHistory()`）。
///
/// 仅当「AiReady 且有消息」时显示——select 派生，消息变化不触发本按钮 rebuild
/// （除非显隐真变了）。
class AiAssistantClearAction extends ConsumerWidget {
  const AiAssistantClearAction({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final showClear = ref.watch(
      aiAssistantNotifierProvider.select(
        (s) => s is AiReady && s.messages.isNotEmpty,
      ),
    );
    if (!showClear) return const SizedBox.shrink();
    return IconButton(
      icon: const Icon(Icons.delete_outline),
      tooltip: '清空聊天',
      onPressed: () => _confirmClear(context, ref),
    );
  }

  Future<void> _confirmClear(BuildContext context, WidgetRef ref) async {
    final ok = await NebulaDialog.destructive(
      context,
      title: '清空聊天记录',
      message: '确定清空与 Nebula 助手的所有聊天记录吗？',
      confirmText: '确定清空',
    );
    if (!ok) return;
    // 清空后由 AI 页 `_stateSub` 检测「消息为空」重置入场动画记录
    //（原页面内 _confirmClear 的副作用随入口迁移而改由状态驱动）。
    ref.read(aiAssistantNotifierProvider.notifier).clearHistory();
  }
}
