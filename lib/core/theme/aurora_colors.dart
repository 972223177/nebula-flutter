import 'package:flutter/material.dart';

import 'app_colors.dart';
import 'app_palette.dart';

/// 极光语义色扩展（ThemeExtension，THEME-01）。
///
/// D-01：本类**只引用** [AppColors] 品牌常量（seedDeep / aurora / onDeep /
/// onDeepMuted），不重复硬编码任何 hex；barrier 用 `Colors.black.withValues`
/// 表达，零重复字面量。
///
/// 用途：为「暗色极光主场」提供一组语义化取色点（深底、极光强调、渐变、
/// 深底上的前景/弱化前景、模态遮罩），供业务层经
/// `Theme.of(context).extension<AuroraColors>()` 统一取用，替代散落的
/// `AppColors.seedDeep` / `Color(0x...)` 硬编码。
class AuroraColors extends ThemeExtension<AuroraColors> {
  /// 深底主色（与 Scaffold 背景同源）。
  final Color seedDeep;

  /// 极光青绿强调色。
  final Color aurora;

  /// 极光渐变（aurora → seedDeep），用于 hero / 选中 pill / 顶栏下边线等。
  final Gradient auroraGradient;

  /// 聊天气泡专用渐变（己方消息）。
  ///
  /// 与 [auroraGradient]（accent → seedDeep）不同：气泡右对齐且沿
  /// topLeft→bottomRight 渐变，[auroraGradient] 的终点 seedDeep 与 Scaffold
  /// 深底同色，导致右下角融入背景、白字在亮青绿起点对比度崩塌（~2:1）。
  /// 本 token 取「靛蓝紫 seed → 略偏极光青绿的亮紫派生」，两端均明显亮于
  /// seedDeep 背景、白字全程 WCAG 达标，配合青绿 [AuroraColors.aurora] 光晕
  /// 保留极光品牌感。明暗两态复用同一紫系渐变（己方气泡始终深底 + 白字）。
  final Gradient bubbleGradient;

  /// 深底上的主前景色（标题 / 正文）。
  final Color onDeep;

  /// 深底上的弱化前景色（次要文本 / 图标）。
  final Color onDeepMuted;

  /// 模态遮罩色（深底场景下的 scrim）。
  final Color barrier;

  /// 在线状态点色（CORE-08）：统一散落的「在线绿点」语义色，杜绝硬编码。
  ///
  /// 业务组件（如 [NebulaAvatar] 的 presence 在线点）取此色而非 `AppColors.success`
  /// 字面量，保证在线点颜色随主题亮度切换由 token 集中控制。
  final Color presence;

  /// 主品牌色（M3 seed），电光靛蓝紫。
  final Color seed;

  /// [aurora] 上的对比前景色（极光主色上的文字与图标）。
  final Color onAurora;

  /// 成功语义色（绿色 badge / 状态点）。
  final Color success;

  /// 警告语义色（黄色 badge / 状态点）。
  final Color warning;

  /// 信息语义色（蓝色 badge / 状态点）。
  final Color info;

  /// 危险语义色（红色 badge / 状态点）。
  final Color danger;

  const AuroraColors({
    required this.seedDeep,
    required this.aurora,
    required this.auroraGradient,
    required this.bubbleGradient,
    required this.onDeep,
    required this.onDeepMuted,
    required this.barrier,
    required this.presence,
    required this.seed,
    required this.onAurora,
    required this.success,
    required this.warning,
    required this.info,
    required this.danger,
  });

  /// 由调色板 + 亮度构建极光语义色。
  ///
  /// 暗色：[seedDeep] 作深底、[onDeep]/[onDeepMuted] 作前景、[barrier] 取 40% 黑
  /// （深底场景 scrim）；浅色：[seed] 退化作强调底、[onDeep] 反转为 [onAurora]
  /// 深青绿前景、[barrier] 取 [AppPalette.barrierDark]。
  factory AuroraColors.fromPalette(AppPalette palette, Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    // 气泡渐变：起点 seed（靛蓝紫），终点 seed 向极光青绿 accent 插值 0.2 的亮紫
    // 派生。两端均显著亮于 seedDeep 背景、白字全程清晰，避免 auroraGradient
    // （accent→seedDeep）在右对齐气泡上「右下融入背景 + 亮青绿起点糊字」。
    final bubbleGradient = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: <Color>[
        palette.seed,
        Color.lerp(palette.seed, palette.accent, 0.2)!,
      ],
    );
    return AuroraColors(
      seedDeep: isDark ? palette.seedDeep : palette.seed,
      aurora: palette.accent,
      auroraGradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: <Color>[
          palette.accent,
          isDark ? palette.seedDeep : palette.seed,
        ],
      ),
      bubbleGradient: bubbleGradient,
      onDeep: isDark ? palette.onDeep : palette.onAccent,
      onDeepMuted: isDark
          ? palette.onDeepMuted
          : palette.onAccent.withValues(alpha: 0.7),
      barrier: isDark
          ? Colors.black.withValues(alpha: 0.4)
          : palette.barrierDark,
      presence: palette.success,
      seed: palette.seed,
      onAurora: palette.onAccent,
      success: palette.success,
      warning: palette.warning,
      info: palette.info,
      danger: palette.danger,
    );
  }

  /// 暗色极光主场 token（home field，默认调色板）。
  static final AuroraColors dark =
      AuroraColors.fromPalette(AppPalette.aurora, Brightness.dark);

  /// 浅色 token（默认调色板；品牌色 / 极光强调保留，前景反转为深色以保对比）。
  ///
  /// 浅色主场下不再有「深紫底」，故 [seedDeep] 退化为品牌主色作强调底，
  /// [onDeep]/[onDeepMuted] 反转到深青绿前景（[AppColors.onAurora]），
  /// 避免暗色语义白字在浅 surface 上对比度崩塌；barrier 用
  /// [AppPalette.barrierDark]（浅色用 20% 黑 scrim）。
  static final AuroraColors light =
      AuroraColors.fromPalette(AppPalette.aurora, Brightness.light);

  @override
  AuroraColors copyWith({
    Color? seedDeep,
    Color? aurora,
    Gradient? auroraGradient,
    Gradient? bubbleGradient,
    Color? onDeep,
    Color? onDeepMuted,
    Color? barrier,
    Color? presence,
    Color? seed,
    Color? onAurora,
    Color? success,
    Color? warning,
    Color? info,
    Color? danger,
  }) =>
      AuroraColors(
        seedDeep: seedDeep ?? this.seedDeep,
        aurora: aurora ?? this.aurora,
        auroraGradient: auroraGradient ?? this.auroraGradient,
        bubbleGradient: bubbleGradient ?? this.bubbleGradient,
        onDeep: onDeep ?? this.onDeep,
        onDeepMuted: onDeepMuted ?? this.onDeepMuted,
        barrier: barrier ?? this.barrier,
        presence: presence ?? this.presence,
        seed: seed ?? this.seed,
        onAurora: onAurora ?? this.onAurora,
        success: success ?? this.success,
        warning: warning ?? this.warning,
        info: info ?? this.info,
        danger: danger ?? this.danger,
      );

  @override
  AuroraColors lerp(covariant AuroraColors? other, double t) {
    if (other == null) return this;
    return AuroraColors(
      seedDeep: Color.lerp(seedDeep, other.seedDeep, t)!,
      aurora: Color.lerp(aurora, other.aurora, t)!,
      auroraGradient: Gradient.lerp(auroraGradient, other.auroraGradient, t)
          as LinearGradient,
      bubbleGradient: Gradient.lerp(bubbleGradient, other.bubbleGradient, t)
          as LinearGradient,
      onDeep: Color.lerp(onDeep, other.onDeep, t)!,
      onDeepMuted: Color.lerp(onDeepMuted, other.onDeepMuted, t)!,
      barrier: Color.lerp(barrier, other.barrier, t)!,
      presence: Color.lerp(presence, other.presence, t)!,
      seed: Color.lerp(seed, other.seed, t)!,
      onAurora: Color.lerp(onAurora, other.onAurora, t)!,
      success: Color.lerp(success, other.success, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      info: Color.lerp(info, other.info, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
    );
  }
}
