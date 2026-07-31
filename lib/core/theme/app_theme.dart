import 'dart:async';

import 'package:animations/animations.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/app_colors.dart';
import 'package:nebula_flutter/core/theme/app_palette.dart';
import 'package:nebula_flutter/core/theme/app_typography.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';
import 'package:nebula_flutter/core/theme/app_icon_size.dart';
import 'package:nebula_flutter/core/utils/providers.dart';
import 'package:nebula_flutter/router/route_transitions.dart';

/// 应用主题定义。
///
/// 采用 Material Design 3 ColorScheme.fromSeed，主 seed 为电光靛蓝紫
/// [AppColors.seed]，并注入极光青绿 [AppColors.aurora] 作为 tertiary 互补色，
/// 构成"暗色极光 / Glow"视觉体系。暗色为默认主题，光晕替代硬投影。
class AppTheme {
  /// 浅色主题（默认调色板）。
  static ThemeData get light => _build(Brightness.light);

  /// 暗色主题（默认调色板，极光视觉主场）。
  static ThemeData get dark => _build(Brightness.dark);

  /// 由 (亮度, 调色板) 构建主题。默认 [AppPalette.aurora] 保证与既有
  /// [light]/[dark] 像素等价；后续 phase 传入不同 [AppPalette] 即可换肤。
  static ThemeData fromPalette(
    Brightness brightness, [
    AppPalette palette = AppPalette.aurora,
  ]) =>
      _build(brightness, palette);

  static ThemeData _build(
    Brightness brightness, [
    AppPalette palette = AppPalette.aurora,
  ]) {
    final base = ColorScheme.fromSeed(
      seedColor: palette.seed,
      brightness: brightness,
    );
    // 注入极光青绿互补色，使 glow / tertiary 语义具备现成取色点。
    final scheme = base.copyWith(
      tertiary: palette.accent,
      onTertiary: palette.onAccent,
      tertiaryContainer: palette.accent.withValues(alpha: 0.16),
      onTertiaryContainer: palette.accent,
    );
    final bool isDark = brightness == Brightness.dark;
    final textTheme = AppTypography.build(scheme, brightness);
    // 全栈级派生: 暗色下 TextField 默认填充色用 auroraColors.onDeep @ 0.08
    // （与终极扫尾的 inputBg 同模式）；light 保持 M3 stock surfaceContainerHighest。
    // 提前派生避免在 InputDecorationTheme 内重复 fromPalette()。
    final auroraColors = AuroraColors.fromPalette(palette, brightness);

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      textTheme: textTheme,
      // 暗色极光主场：scaffold 背景与 AppColors.seedDeep 同源（与启动期
      // 5 端底色 commit 3906751、Android SplashScreen commit 433c78b
      // 保持视觉一致，避免 splash → home 颜色跳变）。
      // light 模式保持 stock M3 `scheme.surface` 平涂。
      scaffoldBackgroundColor: isDark ? palette.seedDeep : scheme.surface,

      // ── AppBar ──
      appBarTheme: AppBarTheme(
        centerTitle: true,
        elevation: 0,
        scrolledUnderElevation: isDark ? 0 : 1,
        // 暗色极光：AppBar 透明以让 Scaffold 底色（seedDeep + 极光渐变）
        // 透出，与沉浸式 Scaffold（extendBodyBehindAppBar）协同形成玻璃感；
        // light 模式保持 stock `scheme.surface`。
        backgroundColor: isDark ? AppColors.transparent : scheme.surface,
        foregroundColor: scheme.onSurface,
        // 暗色下避免滚动时 surfaceTint 染色覆盖极光底。
        surfaceTintColor: isDark ? AppColors.transparent : null,
        titleSpacing: AppSpacing.lg,
        actionsPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.xs,
          vertical: AppSpacing.none,
        ),
        toolbarHeight: 64,
        iconTheme: IconThemeData(color: scheme.onSurface, size: AppIconSize.lg),
        actionsIconTheme:
            IconThemeData(color: scheme.onSurface, size: AppIconSize.lg),
      ),

      // ── Card（暗色下 1px 描边替代硬投影）──
      // 暗色极光主场：elevation 0 + shadowColor null + 1px outlineVariant
      // 描边，让 Card 退化为「带细描边的容器」，避免 M3 stock 阴影在暗色
      // 下与极光语言冲突；light 模式保留原 elevation 0.5 + 无描边。
      cardTheme: CardThemeData(
        elevation: isDark ? 0 : 0.5,
        shadowColor: null,
        // 全栈级派生: 暗色下 Card 容器底色走 auroraColors.onDeep@0.08
        // （与 sectionBg 派生同源但略亮，作为「浮起卡片」层次感），
        // light 保持 M3 stock surfaceContainer。
        color: isDark
            ? auroraColors.onDeep.withValues(alpha: 0.08)
            : scheme.surfaceContainer,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
          side: isDark
              ? BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.3))
              : BorderSide.none,
        ),
        margin: AppSpacing.cardMargin,
      ),

      // ── ListTile ──
      listTileTheme: ListTileThemeData(
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.listHorizontal,
          vertical: AppSpacing.listVertical,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        ),
        minVerticalPadding: AppSpacing.sm,
        iconColor: scheme.onSurfaceVariant,
      ),

      // ── Input ──
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        // 全栈级: 暗色下用 auroraColors.onDeep @ 0.08（与 inputBg 同模式），
        // 惠及所有未显式设 fillColor 的 TextField（chat_input_bar / ai_input_bar
        // 已显式设 fillColor 不受全局影响）；light 保持 M3 stock 派生。
        fillColor: isDark
            ? auroraColors.onDeep.withValues(alpha: 0.08)
            : scheme.surfaceContainerHighest.withValues(alpha: 0.5),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
          borderSide: BorderSide(color: scheme.outline.withValues(alpha: 0.5)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
          borderSide: BorderSide(color: scheme.outline.withValues(alpha: 0.3)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
          borderSide: BorderSide(color: scheme.primary, width: 2),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.lg,
        ),
      ),

      // ── Buttons ──
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(64, AppSpacing.touchTarget),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
          ),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          minimumSize: const Size(64, AppSpacing.touchTarget),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(64, AppSpacing.touchTarget),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(64, AppSpacing.textButtonHeight),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
          ),
        ),
      ),

      // ── Chips ──
      // 暗色极光主场：chip 选中态用 primary @ 15% 半透明底（与「极光光晕」
      // 视觉同源，呼应主品牌色贯穿），未选中态保留 outlineVariant 1px 描边。
      // light 模式走 stock M3（无 selectedColor / 无描边）。
      // 注：selected glow（AppElevation.glow 包裹）需要重写 build 链路，
      // 当前用 selectedColor + side 表达「选中」语义，已足够视觉区分。
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
          side: isDark
              ? BorderSide(
                  color: scheme.outlineVariant.withValues(alpha: 0.3),
                )
              : BorderSide.none,
        ),
        selectedColor: isDark ? scheme.primary.withValues(alpha: 0.15) : null,
        checkmarkColor: isDark ? scheme.primary : null,
        iconTheme: IconThemeData(
          color: scheme.onSurfaceVariant,
          size: AppIconSize.sm,
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: 0,
        ),
      ),

      // ── FAB ──
      // 注：本 Flutter 版本 FloatingActionButtonThemeData 无 shadowColor 参数，
      // 主题层无法表达极光光晕；暗色光晕须在建 FAB 的组件处用 BoxShadow 实现，
      // 故此处沿用 M3 stock elevation 2（零视觉变化）。
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        elevation: 2,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
        ),
      ),

      // ── Divider ──
      dividerTheme: DividerThemeData(
        space: 1,
        thickness: 0.5,
        color: scheme.outlineVariant.withValues(alpha: 0.5),
      ),

      // ── BottomNav ──
      // 暗色下 BottomNav 透明，与 AppBar 协同让 Scaffold 底色（seedDeep +
      // 极光渐变）贯通上下两端；light 模式保持 stock。
      // 注：BottomNavigationBarThemeData 不暴露 surfaceTintColor 字段，
      // 滚动时的 tint 抑制走 Scaffold 端 extendBody / systemOverlayStyle 协同。
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        elevation: 0,
        type: BottomNavigationBarType.fixed,
        backgroundColor: isDark ? AppColors.transparent : scheme.surface,
        selectedItemColor: AppColors.aurora,
        unselectedItemColor: scheme.onSurfaceVariant,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: isDark ? AppColors.transparent : scheme.surface,
        indicatorColor:
            isDark ? AppColors.transparent : scheme.surfaceContainerHighest,
        iconTheme: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return IconThemeData(
              color: isDark ? AppColors.aurora : scheme.onSurface,
              size: AppIconSize.lg,
            );
          }
          return IconThemeData(color: scheme.onSurfaceVariant, size: AppIconSize.lg);
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final base = AppTypography.build(scheme, brightness).labelMedium;
          if (states.contains(WidgetState.selected)) {
            return base?.copyWith(
              color: isDark ? AppColors.aurora : scheme.onSurface,
            );
          }
          return base?.copyWith(color: scheme.onSurfaceVariant);
        }),
      ),

      // ── SegmentedButton（令牌位，D-13-04 组件抽取自带增补）──
      // [NebulaSegmented] 内部自管直角样式（不依赖此 theme 渲染），但此处
      // 注册同源自 colorScheme 的 SegmentedButtonThemeData 作令牌位，供未来
      // 直接用 M3 SegmentedButton 的组件取用：直角无圆角、outlineVariant 边框、
      // 选中 secondaryContainer 浅填充（克制取向，非 aurora 渐变 pill）。
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          shape: WidgetStateProperty.all(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.zero,
              side: BorderSide(color: scheme.outlineVariant),
            ),
          ),
          // 选中态：secondaryContainer 浅填充；未选中透明（克制取向，
          // 与 NebulaSegmented 视觉同源，非 aurora 渐变 pill）。
          backgroundColor: WidgetStateProperty.resolveWith((states) =>
              states.contains(WidgetState.selected)
                  ? scheme.secondaryContainer
                  : Colors.transparent),
          foregroundColor: WidgetStateProperty.resolveWith((states) =>
              states.contains(WidgetState.selected)
                  ? scheme.onSecondaryContainer
                  : scheme.onSurfaceVariant),
        ),
      ),

      // ── Dialog / Sheet / Drawer（统一 28dp 圆角 + 暗色极光主场）──
      // 暗色极光主场：
      // - 弹窗/底部 sheet/drawer 底色走 seedDeep @ 95% alpha（与背景层同源
      //   但保留微弱透出，让背景层极光渐变在面板边缘外圈可见）。
      // - 弹窗遮罩（barrierColor）改为 Color(0x33000000)（20% 黑）让背景
      //   层极光渐变不被完全遮黑；M3 默认 Colors.black54（32%）太厚，
      //   视觉上"遮罩透明但看上去很黑"。
      // - 靠 elevation + 主色 shadow 浮在背景层之上，视觉上是"面板融入
      //   背景层、靠光晕浮起"。
      // light 模式走 stock M3 surfaceContainerHigh（drawer 同理）。
      dialogTheme: DialogThemeData(
        backgroundColor: isDark
            ? AppColors.seedDeep.withValues(alpha: 0.95)
            : null,
        barrierColor: isDark ? AppColors.barrierDark : null,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusXl),
        ),
        elevation: isDark ? 8 : 3,
        shadowColor: isDark ? scheme.primary.withValues(alpha: 0.18) : null,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: isDark
            ? AppColors.seedDeep.withValues(alpha: 0.95)
            : null,
        // 注：BottomSheetThemeData 没有 barrierColor 字段，
        // showModalBottomSheet 的遮罩需调用方显式传 barrierColor。
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(AppSpacing.radiusXl),
          ),
        ),
        elevation: isDark ? 8 : 3,
        shadowColor: isDark ? scheme.primary.withValues(alpha: 0.18) : null,
      ),
      drawerTheme: DrawerThemeData(
        backgroundColor: isDark
            ? AppColors.seedDeep.withValues(alpha: 0.95)
            : null,
        elevation: isDark ? 8 : 16,
        shadowColor: isDark ? scheme.primary.withValues(alpha: 0.18) : null,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.horizontal(
            right: Radius.circular(AppSpacing.radiusXl),
          ),
        ),
      ),

      // ── SnackBar（极光青绿强调）──
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
        ),
        backgroundColor: scheme.inverseSurface,
        contentTextStyle: TextStyle(color: scheme.onInverseSurface),
        actionTextColor: scheme.tertiary,
      ),

      // ── 进度 / 指示 ──
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: scheme.primary,
        linearTrackColor: scheme.surfaceContainerHighest,
      ),

      // ── ComponentTheme 补齐（THEME-10）──
      tabBarTheme: TabBarThemeData(
        labelColor: scheme.onSurface,
        unselectedLabelColor: scheme.onSurfaceVariant,
        indicatorColor: AppColors.aurora,
        dividerColor: scheme.outlineVariant,
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: isDark ? scheme.surfaceContainerHighest : scheme.inverseSurface,
          borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
        ),
        textStyle: TextStyle(
          color: isDark ? scheme.onSurface : scheme.onInverseSurface,
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: isDark ? scheme.surfaceContainerHighest : null,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        ),
        textStyle: TextStyle(color: scheme.onSurface),
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: AppColors.aurora,
        selectionColor: AppColors.aurora.withValues(alpha: 0.3),
        selectionHandleColor: AppColors.aurora,
      ),
      splashFactory: InkRipple.splashFactory,
      highlightColor: AppColors.aurora.withValues(alpha: 0.12),

      // ── 图标 ──
      iconTheme: IconThemeData(color: scheme.onSurface, size: AppIconSize.md),
      primaryIconTheme: IconThemeData(color: scheme.onPrimary, size: AppIconSize.md),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: scheme.onSurface,
          iconSize: AppIconSize.lg,
        ),
      ),

      // ── 滚动条（极光细线）──
      scrollbarTheme: ScrollbarThemeData(
        thickness: WidgetStateProperty.all(6),
        radius: const Radius.circular(AppSpacing.radiusXs),
        thumbColor: WidgetStateProperty.all(
          scheme.primary.withValues(alpha: 0.4),
        ),
      ),

      // ── 页面过渡 ──
      // Android 必须用**可逆的位移过渡**才兼容系统「预测返回」（Predictive Back）
      // 的返回预览：FadeThrough（淡入+微缩放）是非位移过渡，会让边缘侧滑返回时
      // 看不到上一页预览而失效。故 Android 用 [SlidePageTransitionsBuilder]
      // （纯左右滑动，完全可逆）。
      // iOS/macOS/Windows/Linux 不存在 Android 预测返回机制，保留 M3 Expressive
      // FadeThrough 统一节奏以强化切换观感。
      // Chat 路由（/conversations/:id）单独用 [SharedAxisTransition] 水平位移，
      // 本质仍是位移类过渡，已满足可逆，无需改动。
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: <TargetPlatform, PageTransitionsBuilder>{
          TargetPlatform.android: PredictiveSlidePageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.windows: FadeThroughPageTransitionsBuilder(),
          TargetPlatform.linux: FadeThroughPageTransitionsBuilder(),
        },
      ),
    ).copyWith(
      // 暗色极光主场语义色扩展（THEME-01）：经
      // `Theme.of(context).extension<AuroraColors>()` 取用深底 / 极光 / 渐变
      // / 前景 / 遮罩，替代散落的 AppColors.seedDeep / Color(0x...) 硬编码。
      extensions: <ThemeExtension<dynamic>>[
        AuroraColors.fromPalette(palette, brightness),
      ],
    );
  }

  /// AppBar 底部 1px 极光渐变下边线 — 暗色极光主场视觉锚点。
  ///
  /// 嵌入位置：作为 `AppBar.bottom`（`PreferredSizeWidget`）。
  /// - **仅暗色下视觉有效**：渐变色（`AppColors.auroraGradient`）在 light
  ///   surface 上对比度不足，故 light 模式由调用方在 dark 判断下注入；
  /// - **1px 视觉权重**：与列表项分隔线（`AppSpacing.divider` 0.5dp）
  ///   形成「极光 1dp 顶 → 内容 → 极光 1dp 底」的纵向骨架；
  /// - **不影响 AppBar 高度统计**：PreferredSize 高度 1 + toolbarHeight
  ///   64 = 65dp，加 `actionsPadding` 后整体仍接近原生 AppBar 视觉尺寸。
  ///
  /// **不接管任何返回 / 路由行为**：仅作为视觉装饰 widget，不拦截 hitTest、
  /// 不挂 Navigator observer，与 7dbdf7f / 31c4099 / 871af10 / 3af0715
  /// 已建立的返回链路完全解耦。
  static PreferredSizeWidget appBarBottomHairline() {
    return const PreferredSize(
      preferredSize: Size.fromHeight(1),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: AppColors.auroraGradient),
        ),
        child: SizedBox(height: 1),
      ),
    );
  }
}

/// 主题模式 Provider。默认 [ThemeMode.dark]（暗色极光为主场），
/// 用户切换后写入 [SharedPreferences] 持久化，重启不再回退到暗色。
final themeProvider = NotifierProvider<ThemeNotifier, ThemeMode>(
  ThemeNotifier.new,
);

class ThemeNotifier extends Notifier<ThemeMode> {
  static const String _prefsKey = 'app_theme_mode';

  @override
  ThemeMode build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    final saved = prefs.getString(_prefsKey);
    if (saved == null) return ThemeMode.dark;
    return ThemeMode.values.firstWhere(
      (m) => m.name == saved,
      orElse: () => ThemeMode.dark,
    );
  }

  /// 切换主题模式并持久化用户偏好。
  ///
  /// 写入为异步、不阻塞 UI；即便写入失败也仅丢失本次持久化，无业务影响。
  void setMode(ThemeMode mode) {
    state = mode;
    final prefs = ref.read(sharedPreferencesProvider);
    unawaited(prefs.setString(_prefsKey, mode.name));
  }
}

/// 当前品牌调色板 Provider。默认 [AppPalette.aurora]；后续 phase 可由设置页
/// 切换并持久化（SharedPreferences），切换后主题随 [AppTheme.fromPalette] 重建。
///
/// 与 [themeProvider]（明暗）正交：二者组合决定最终视觉，消费方无需感知。
final paletteProvider = NotifierProvider<PaletteNotifier, AppPalette>(
  PaletteNotifier.new,
);

class PaletteNotifier extends Notifier<AppPalette> {
  static const String _prefsKey = 'app_palette_id';

  @override
  AppPalette build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    final saved = prefs.getString(_prefsKey);
    if (saved == null) return AppPalette.aurora;
    return AppPalette.values.firstWhere(
      (p) => p.id == saved,
      orElse: () => AppPalette.aurora,
    );
  }

  /// 切换品牌调色板并持久化偏好。
  void setPalette(AppPalette palette) {
    state = palette;
    final prefs = ref.read(sharedPreferencesProvider);
    unawaited(prefs.setString(_prefsKey, palette.id));
  }
}


