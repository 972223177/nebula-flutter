import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/theme/app_elevation.dart';
import 'package:nebula_flutter/core/theme/app_motion.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';
import 'package:nebula_flutter/features/ai_assistant/providers/persona_provider.dart'
    show currentPersonaProvider;
import 'package:nebula_flutter/features/ai_assistant/ui/widgets/character_picker_sheet.dart';

/// 底部导航中间槽的 AI 助手浮起圆钮（突出化样式，区别于两侧 tab）。
///
/// 交互：
/// - **单击** → [onTap]（调用方 `goBranch(1)` 切到 AI 助手 tab）；
/// - **长按** → 打开角色选择面板（[showCharacterPickerSheet]）——与
///   「点 AI 助手条目头像切角色」等价的快捷入口；显式入口另在 AI 页 AppBar
///   （`AiAssistantPersonaAction`），避免长按手势不可发现。
///
/// 视觉：圆钮内容 = 当前人格 emoji（[currentPersonaProvider]），头像即角色；
/// 渐变/光晕遵循极光派生铁律——暗色取 [AuroraColors.auroraGradient] + glow，
/// light 模式回落 M3 主色实色渐变（不写死 hex）。
class AiAssistantCenterTabButton extends ConsumerWidget {
  /// 选中态（加强光晕 + 描边）。
  ///
  /// 当前形态为二级页面入口（push 全屏后本入口被遮盖），恒为 `false`；
  /// 保留参数以支持将来若回归「常驻 tab」形态时的选中态视觉。
  final bool selected;

  /// 单击回调（打开 AI 助手二级页面）。
  final VoidCallback onTap;

  const AiAssistantCenterTabButton({
    super.key,
    this.selected = false,
    required this.onTap,
  });

  /// 圆钮直径：明显大于两侧 24dp 图标，形成「中间突出」的视觉层级。
  static const double size = 52;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final aurora = isDark ? theme.extension<AuroraColors>() : null;

    final persona = ref.watch(currentPersonaProvider).value;
    // 空 emoji 兜底（存量人格可能 avatarEmoji=''，与 AI 页/AppBar 入口同款防御）。
    final emoji = (persona?.avatarEmoji.isNotEmpty ?? false)
        ? persona!.avatarEmoji
        : '🤖';

    // 渐变取 AuroraColors 扩展；未注入时回落主色实色渐变（不写死 hex）。
    final gradient = aurora?.auroraGradient ??
        LinearGradient(colors: <Color>[scheme.primary, scheme.primary]);
    final glowColor = aurora?.aurora ?? scheme.primary;
    final ringColor = aurora?.onDeep ?? scheme.onPrimary;

    return Semantics(
      button: true,
      selected: selected,
      label: 'AI 助手',
      child: GestureDetector(
        onTap: onTap,
        onLongPress: () => showCharacterPickerSheet(context, ref),
        child: AnimatedContainer(
          duration: AppMotion.fast,
          curve: AppMotion.standard,
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: gradient,
            border: selected
                ? Border.all(color: ringColor.withValues(alpha: 0.9), width: 2)
                : null,
            boxShadow: AppElevation.glow(
              glowColor,
              opacity: selected ? 0.55 : 0.28,
              blur: selected ? 20 : 12,
            ),
          ),
          child: Text(emoji, style: const TextStyle(fontSize: 24)),
        ),
      ),
    );
  }
}
