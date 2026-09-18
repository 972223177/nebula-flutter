import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/features/ai_assistant/providers/persona_provider.dart'
    show currentPersonaProvider;
import 'package:nebula_flutter/features/ai_assistant/ui/widgets/character_picker_sheet.dart';

/// AI 助手 AppBar 的「切换角色」入口。
///
/// 显示当前人格 emoji（[currentPersonaProvider]），点击打开角色选择面板
/// （[showCharacterPickerSheet]，含选择 / 自定义创建 / 编辑 / 删除）。
///
/// 为什么需要显式入口：AI 助手 tab 化后，原「会话列表条目头像 → 切角色」的
/// 唯一入口被移除，长按中心圆钮是隐藏手势、可发现性不足——本按钮与
/// 中心圆钮长按共用同一面板，形成「显式 + 快捷」双入口。
class AiAssistantPersonaAction extends ConsumerWidget {
  const AiAssistantPersonaAction({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final persona = ref.watch(currentPersonaProvider).value;
    // 空 emoji 兜底（存量人格可能 avatarEmoji=''）。
    final emoji = (persona?.avatarEmoji.isNotEmpty ?? false)
        ? persona!.avatarEmoji
        : '🤖';

    return IconButton(
      tooltip: '切换角色',
      icon: Text(emoji, style: const TextStyle(fontSize: 20)),
      onPressed: () => showCharacterPickerSheet(context, ref),
    );
  }
}
