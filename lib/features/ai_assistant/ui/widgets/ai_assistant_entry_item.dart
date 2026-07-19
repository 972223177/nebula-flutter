import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../providers/ai_assistant_entry_provider.dart';
import 'ai_assistant_entry_tile.dart';

/// 会话列表中的 AI 助手虚拟条目。
///
/// 纯展示组件：仅消费 [aiAssistantEntryProvider] 的状态——
/// [AiAssistantEntryReady.preparing] 驱动 tile 的等待 UI，[AiAssistantEntryNavigate]
/// 经 [ref.listen] 触发导航；点击只发出 `open()` 意图，不承载任何业务逻辑。
///
/// 始终渲染 [AiAssistantEntryTile]（commit `060bf6c` 改为「始终显示入口」，
/// 无模型时点击引导去下载）。
///
/// 分组视觉现已由 [NebulaGroup] 容器在调用方统一管理，本组件不再透传
/// [isFirstInGroup] / [isLastInGroup] / [groupColor]。
class AiAssistantEntryItem extends ConsumerWidget {
  const AiAssistantEntryItem({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(aiAssistantEntryProvider);

    // 导航副作用统一由 ViewModel 状态驱动，符合项目 MVN 约定（login/register 等同款）。
    ref.listen<AiAssistantEntryState>(aiAssistantEntryProvider, (_, next) {
      if (next is AiAssistantEntryNavigate) context.push(next.route);
    });

    final loading = state is AiAssistantEntryReady && state.preparing;
    return AiAssistantEntryTile(
      onTap: () => ref.read(aiAssistantEntryProvider.notifier).open(),
      loading: loading,
    );
  }
}
