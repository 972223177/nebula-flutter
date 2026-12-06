import 'package:flutter/material.dart';

import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';
import 'package:nebula_flutter/core/theme/theme_profile.dart';

/// 暗色极光主场统一分隔线 — 极光渐变 1px hairline。
///
/// `auroraGradient` 三色（5B5BD6 → 7B5CF0 → 00B8A9）水平铺开，强化
/// "主品牌色贯穿"视觉语汇。AppBar 底部 hairline 见
/// `nebula_scaffold.dart` `_AppBarWithHairline`（已弱化为 outlineVariant
/// 单一色，与本组件刻意区分：AppBar 走"低调背景边界"，列表走"极光品牌骨架"）。
///
/// **三种使用语义**（用 named constructor 强制区分，避免散落的
/// `padding: EdgeInsets.zero` / `padding: EdgeInsets.only(left: 64)`
/// 在仓库里反复出现造成视觉不一致）：
///
/// 1. **`NebulaDivider()`（默认）** — 列表 tile separator
///   `padding.left = 16dp`，与 [NebulaListTile] / 标准 `ListTile` 的
///   `contentPadding.horizontal` 一致，hairline 从 leading icon 右边缘开始。
///   用于 `ListView.separated(separatorBuilder: (_, _) => NebulaDivider())`，
///   替代 stock M3 `Divider`（16dp left padding + outlineVariant 灰线）。
///
/// 2. **`NebulaDivider.fullWidth()`** — 横贯分隔
///   `padding = EdgeInsets.zero`，hairline 横贯左右无内边距。用于
///   section 内部 / 非 ListTile 场景（如日志页 tag 栏与日志列表之间、
///   创建群页"已选择 X 位好友"提示与好友列表之间）。
///
/// 3. **`NebulaDivider.indent(double)`** — 自定义左侧缩进
///   `padding = EdgeInsets.only(left: <传入值>)`。用于嵌套层级（如
///   `character_picker` 内的 44dp 头像列表，缩进 64dp 与 leading 头像
///   右边缘对齐，替代 stock `Divider(indent: 64)`）。
///
/// **设计权衡**：
/// - `padding.right` 默认 0，让 hairline 横贯到 right edge，呼应"右侧无边"
///   的极光品牌骨架视觉。
/// - `height` 默认 1dp（与 stock M3 Divider 一致），auroraGradient 在 1dp 内
///   仍可区分三色（hairline 视觉效果而非色块）。
///
/// **不接管任何返回 / 路由行为**：纯视觉装饰，与 7dbdf7f / 31c4099 / 871af10 /
/// 3af0715 已建立的返回链路完全解耦。
class NebulaDivider extends StatelessWidget {
  /// 高度（dp）。默认 1dp。
  final double height;

  /// 内边距（控制 hairline 起点和终点）。
  final EdgeInsetsGeometry padding;

  /// 渐变色；为 `null` 时取当前主题的
  /// [AuroraColors.auroraGradientColors]（随调色板切换），主题未注册扩展时
  /// 回落 `tertiary → primary`。默认值不再写死品牌常量。
  final List<Color>? colors;

  /// 列表 tile separator（默认 left 16dp）。
  const NebulaDivider({
    super.key,
    this.height = 1,
    this.padding = const EdgeInsets.only(left: AppSpacing.lg),
    this.colors,
  });

  /// 横贯分隔线（无内边距）。
  ///
  /// 适用于 section 内部 / 非 ListTile 场景的分隔，如日志页 tag 栏与日志
  /// 列表之间、创建群页"已选择 X 位好友"提示与好友列表之间。
  const NebulaDivider.fullWidth({
    super.key,
    this.height = 1,
    this.colors,
  }) : padding = EdgeInsets.zero;

  /// 自定义左侧缩进的分隔线。
  ///
  /// 适用于嵌套层级（如 `character_picker` 内的 44dp 头像列表，缩进 64dp
  /// 与 leading 头像右边缘对齐，替代 stock `Divider(indent: 64)`）。
  ///
  /// **非 const 构造**：[EdgeInsets.only] 接收 runtime `left` 参数无法构成
  /// const 表达式，故本构造器去 `const`；调用方也不可加 `const` 前缀。
  NebulaDivider.indent(
    double left, {
    super.key,
    this.height = 1,
    this.colors,
  }) : padding = EdgeInsets.only(left: left);

  @override
  Widget build(BuildContext context) {
    // 未显式传色时从主题扩展取色（支持换肤）；扩展缺失再回落 scheme 语义色，
    // 全程不做 Gradient → List<Color> 的强转。
    final theme = Theme.of(context);
    final shape = context.shapeTokens;
    // gradientEnabled=false 的 profile（去装饰化）：退化为中性细线。
    final effectiveColors = !shape.gradientEnabled
        ? null
        : colors ??
            theme.extension<AuroraColors>()?.auroraGradientColors ??
            <Color>[theme.colorScheme.tertiary, theme.colorScheme.primary];
    return Padding(
      padding: padding,
      child: SizedBox(
        height: height,
        child: DecoratedBox(
          decoration: effectiveColors == null
              ? BoxDecoration(color: theme.colorScheme.outlineVariant)
              : BoxDecoration(
                  gradient: LinearGradient(colors: effectiveColors),
                ),
        ),
      ),
    );
  }
}
