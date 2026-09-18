import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:nebula_flutter/core/constants/route_paths.dart';
import 'package:nebula_flutter/features/ai_assistant/providers/ai_assistant_entry_provider.dart';
import 'package:nebula_flutter/features/ai_assistant/providers/persona_provider.dart'
    show currentPersonaProvider;
import 'package:nebula_flutter/features/ai_assistant/ui/widgets/ai_assistant_entry_tile.dart';
import 'package:nebula_flutter/features/ai_assistant/ui/widgets/character_picker_sheet.dart';

/// 会话列表中的 AI 助手虚拟条目。
///
/// 纯展示组件：仅消费 [aiAssistantEntryProvider] 的状态——
/// [AiAssistantEntryReady.preparing] 驱动 tile 的等待 UI，[AiAssistantEntryNavigate]
/// 经 [ref.listen] 触发导航；点击只发出 `open()` 意图，不承载任何业务逻辑。
///
/// 头像与副标题展示当前人格（[currentPersonaProvider]），点击头像弹角色选择
/// 面板（[showCharacterPickerSheet]）——切人格独立于进入页面，不触发本地模型加载。
///
/// 始终渲染 [AiAssistantEntryTile]（commit `060bf6c` 改为「始终显示入口」，
/// 无模型时点击引导去下载）。
///
/// 软分组参数 [isFirstInGroup]/[isLastInGroup] 由调用方（会话列表页）传入，
/// 与 ConversationTile 共享同一组背景和圆角归属。
class AiAssistantEntryItem extends ConsumerWidget {
  final bool isFirstInGroup;
  final bool isLastInGroup;

  const AiAssistantEntryItem({
    super.key,
    this.isFirstInGroup = false,
    this.isLastInGroup = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(aiAssistantEntryProvider);

    // 导航副作用统一由 ViewModel 状态驱动，符合项目 MVN 约定（login/register 等同款）。
    ref.listen<AiAssistantEntryState>(aiAssistantEntryProvider, (_, next) {
      if (next is! AiAssistantEntryNavigate) return;
      // AI 助手页已是 shell 中间分支（底部 tab）：用 go 切分支，
      // push 会重复压入 shell（该路径已在路由树内）。模型设置等顶层全屏
      // 路由保持 push（保留返回栈）。
      // 过渡说明：本入口在导航栏中心钮落地后移除，届时统一由 goBranch 切换。
      if (next.route == RoutePaths.aiAssistant) {
        context.go(next.route);
        return;
      }
      context.push(next.route);
    });

    final persona = ref.watch(currentPersonaProvider).value;
    final loading = state is AiAssistantEntryReady && state.preparing;
    // 空 emoji 兜底（防御）：存量人格可能 avatarEmoji=''（早期播种/旧自定义
    // 角色），tile 头像不得渲染空——与 seedBuiltinPersonas 的修复双保险。
    final personaEmoji = (persona?.avatarEmoji.isNotEmpty ?? false)
        ? persona!.avatarEmoji
        : '🤖';
    // subtitle（消息概要位）：显示默认 AI 会话最近一条消息，与普通会话 tile
    // 的 lastMessagePreview 语义一致；无消息时显示引导文案（不再显示人格名）。
    final preview = ref.watch(aiAssistantEntryPreviewProvider).value;
    final subtitle = (preview != null && preview.trim().isNotEmpty)
        ? preview
        : '开始和 Nebula 助手聊天';
    return AiAssistantEntryTile(
      onTap: () => ref.read(aiAssistantEntryProvider.notifier).open(),
      onPersonaTap: () => showCharacterPickerSheet(context, ref),
      personaEmoji: personaEmoji,
      subtitle: subtitle,
      loading: loading,
      isFirstInGroup: isFirstInGroup,
      isLastInGroup: isLastInGroup,
    );
  }
}
