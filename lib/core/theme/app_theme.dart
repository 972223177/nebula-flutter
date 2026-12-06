import 'dart:async';

import 'package:animations/animations.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/app_colors.dart';
import 'package:nebula_flutter/core/theme/app_palette.dart';
import 'package:nebula_flutter/core/theme/app_typography.dart';
import 'package:nebula_flutter/core/theme/theme_profile.dart';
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
  /// 浅色主题（默认 `ThemeProfile`）。
  static ThemeData get light =>
      build(const ThemeProfile(palette: AppPalette.aurora), Brightness.light);

  /// 暗色主题（默认 `ThemeProfile`，视觉主场）。
  static ThemeData get dark =>
      build(const ThemeProfile(palette: AppPalette.aurora), Brightness.dark);

  /// 便捷构造：仅换调色板（形状 / 高程用默认 [ThemeProfile] 取值）。
  ///
  /// 默认 [AppPalette.aurora] 保证与既有 [light]/[dark] 像素等价。
  static ThemeData fromPalette(
    Brightness brightness, [
    AppPalette palette = AppPalette.aurora,
  ]) =>
      build(ThemeProfile(palette: palette), brightness);

  /// 由「主题档案 + 亮度」构建主题。
  ///
  /// [profile] 决定品牌色族（[AppPalette]）与形状 / 高程令牌
  /// （[ShapeTokens] / [ElevationTokens]）；三者都以 [ThemeExtension] 注册，
  /// 组件经 `Theme.of(context).extension<...>()` 读取，换档案无需改业务代码。
  static ThemeData build(ThemeProfile profile, Brightness brightness) {
    final palette = profile.palette;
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
    // 换肤取色点：一律取当前 [AppPalette]，不写死品牌常量——换色板时
    // 底栏选中色 / 面板底色 / 光标选区 / 高亮会整站跟随。
    final Color accent = palette.accent;
    // 页面 / 面板底色：所有调色板共享的中性墨底（换肤不换底）。
    final Color background = palette.background;
    final Color scrimColor = palette.barrierDark;
    final textTheme = AppTypography.build(scheme, brightness);
    // 全栈级派生: 暗色下 TextField 默认填充色用 auroraColors.onDeep @ 0.08
    // （与终极扫尾的 inputBg 同模式）；light 保持 M3 stock surfaceContainerHighest。
    // 提前派生避免在 InputDecorationTheme 内重复 fromPalette()。
    final auroraColors = AuroraColors.fromPalette(palette, brightness);

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      textTheme: textTheme,
      // 暗色主场背景 = 调色板共享的中性墨底 [AppPalette.background]（非品牌
      // 深紫）：换肤只换品牌色族，底色恒定，启动链（Android/iOS 原生 splash、
      // Flutter splash）因此无需跟随调色板，也不会出现启动跳变。
      // light 模式保持 stock M3 `scheme.surface` 平涂。
      scaffoldBackgroundColor: isDark ? background : scheme.surface,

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
        selectedItemColor: accent,
        unselectedItemColor: scheme.onSurfaceVariant,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: isDark ? AppColors.transparent : scheme.surface,
        indicatorColor:
            isDark ? AppColors.transparent : scheme.surfaceContainerHighest,
        iconTheme: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return IconThemeData(
              color: isDark ? accent : scheme.onSurface,
              size: AppIconSize.lg,
            );
          }
          return IconThemeData(color: scheme.onSurfaceVariant, size: AppIconSize.lg);
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final base = AppTypography.build(scheme, brightness).labelMedium;
          if (states.contains(WidgetState.selected)) {
            return base?.copyWith(
              color: isDark ? accent : scheme.onSurface,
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

      // ── Dialog / Sheet / Drawer（统一 28dp 圆角 + 暗色主场）──
      // 暗色主场：
      // - 弹窗/底部 sheet/drawer 底色走中性墨底 [AppPalette.background] @ 95%
      //   alpha（与页面底同源但保留微弱透出，让背景层极光光晕在面板边缘外圈
      //   可见）。不再用品牌深紫 seedDeep——面板底色不该随调色板漂移。
      // - 弹窗遮罩（barrierColor）改为 Color(0x33000000)（20% 黑）让背景
      //   层极光渐变不被完全遮黑；M3 默认 Colors.black54（32%）太厚，
      //   视觉上"遮罩透明但看上去很黑"。
      // - 靠 elevation + 主色 shadow 浮在背景层之上，视觉上是"面板融入
      //   背景层、靠光晕浮起"。
      // light 模式走 stock M3 surfaceContainerHigh（drawer 同理）。
      dialogTheme: DialogThemeData(
        backgroundColor: isDark
            ? background.withValues(alpha: 0.95)
            : null,
        barrierColor: isDark ? scrimColor : null,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusXl),
        ),
        elevation: isDark ? 8 : 3,
        shadowColor: isDark ? scheme.primary.withValues(alpha: 0.18) : null,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: isDark
            ? background.withValues(alpha: 0.95)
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
            ? background.withValues(alpha: 0.95)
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
        indicatorColor: accent,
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
        cursorColor: accent,
        selectionColor: accent.withValues(alpha: 0.3),
        selectionHandleColor: accent,
      ),
      splashFactory: InkRipple.splashFactory,
      highlightColor: accent.withValues(alpha: 0.12),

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
        profile.shape,
        profile.elevation,
      ],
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

/// 当前品牌调色板 Provider。默认 [AppPalette.aurora]；设置页「外观 → 主题色」
/// 切换后写入 SharedPreferences 并立即生效（主题随 [AppTheme.fromPalette] 重建）。
///
/// 与 [themeProvider]（明暗）正交：二者组合决定最终视觉，消费方无需感知。
final paletteProvider = NotifierProvider<PaletteNotifier, AppPalette>(
  PaletteNotifier.new,
);

/// 品牌调色板偏好的读写。
///
/// 容错策略：无持久化记录（首次启动）或记录已失效（未知 id，如降级 / 手改
/// SharedPreferences）**一律回退 [AppPalette.aurora]**，不抛异常、不留空态。
class PaletteNotifier extends Notifier<AppPalette> {
  static const String _prefsKey = 'app_palette_id';

  @override
  AppPalette build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    final saved = prefs.getString(_prefsKey);
    if (saved == null) return AppPalette.aurora;
    return AppPalette.byId(saved) ?? AppPalette.aurora;
  }

  /// 切换品牌调色板并持久化偏好。
  void setPalette(AppPalette palette) {
    state = palette;
    final prefs = ref.read(sharedPreferencesProvider);
    unawaited(prefs.setString(_prefsKey, palette.id));
  }
}


