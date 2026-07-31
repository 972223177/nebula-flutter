import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/features/ai_assistant/providers/ai_assistant_partial_text_provider.dart';
import 'package:nebula_flutter/features/ai_assistant/ui/widgets/ai_message_bubble.dart';

/// AI 助手的"正在流式生成"bubble（H2 review 优化后）。
///
/// 与 [AiMessageBubble] 区别：
/// - **依赖外部 partialText provider** — rebuild 仅在此 provider 变化
/// - **不显示 actions** — 流式时无需复制/重生成按钮
///
/// 设计目标：流式生成期间（100+ chunks）只 rebuild 此 widget，
/// 而非整个 ListView。
///
/// 光标动画由 [AiMessageBubble] 内部处理（isGenerating=true 触发），
/// 此处不重复，避免动画资源浪费。
class StreamingMessageBubble extends ConsumerWidget {
  final String roleIcon;

  const StreamingMessageBubble({
    super.key,
    this.roleIcon = '🤖',
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 仅 watch partialText — 流式 chunk 不触发 ListView 整体 rebuild
    final partialText = ref.watch(aiAssistantPartialTextProvider);

    return AiMessageBubble(
      content: partialText,
      isGenerating: true,
      showActions: false,
      roleIcon: roleIcon,
    );
  }
}

