import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/route_paths.dart';
import '../../../model_management/providers/model_provider.dart';
import 'ai_assistant_entry_tile.dart';

/// 会话列表中的 AI 助手虚拟条目。
///
/// 独立 [ConsumerWidget]，自行 watch [aiChatAvailableProvider]：
/// - 仅在 AI 推理可用（已启用且至少落盘一个非 embedding 模型）时渲染 [AiAssistantEntryTile]；
/// - 否则返回零尺寸占位，不占用列表视觉空间，也不触发整列表重建。
///
/// 抽离后 [ConversationListPage] 的 itemBuilder 不再内联 [ref.watch]，
/// 模型状态变化只重建本条目子树。
class AiAssistantEntryItem extends ConsumerWidget {
  const AiAssistantEntryItem({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final aiAvailable = ref.watch(aiChatAvailableProvider);
    if (!aiAvailable) return const SizedBox(width: 0, height: 0);

    return AiAssistantEntryTile(
      onTap: () {
        final modelState = ref.read(modelProviderProvider);
        final hasModel = modelState is ModelProviderReady &&
            modelState.downloadedIds.any((id) => id != 'minilm_embed');
        if (!hasModel) {
          context.push(RoutePaths.modelSetup);
        } else {
          context.push(RoutePaths.aiAssistant);
        }
      },
    );
  }
}
