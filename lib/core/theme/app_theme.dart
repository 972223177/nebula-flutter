import 'dart:async';

import 'package:animations/animations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_spacing.dart';
import 'app_colors.dart';
import 'app_typography.dart';
import '../utils/providers.dart';

/// 应用主题定义。
///
/// 采用 Material Design 3 ColorScheme.fromSeed，主 seed 为电光靛蓝紫
/// [AppColors.seed]，并注入极光青绿 [AppColors.aurora] 作为 tertiary 互补色，
/// 构成"暗色极光 / Glow"视觉体系。暗色为默认主题，光晕替代硬投影。
class AppTheme {
  /// 浅色主题。
  static ThemeData get light => _build(Brightness.light);

  /// 暗色主题（默认，极光视觉主场）。
  static ThemeData get dark => _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final base = ColorScheme.fromSeed(
      seedColor: AppColors.seed,
      brightness: brightness,
    );
    // 注入极光青绿互补色，使 glow / tertiary 语义具备现成取色点。
    final scheme = base.copyWith(
      tertiary: AppColors.aurora,
      onTertiary: AppColors.onAurora,
      tertiaryContainer: AppColors.aurora.withValues(alpha: 0.16),
      onTertiaryContainer: AppColors.aurora,
    );
    final bool isDark = brightness == Brightness.dark;
    final textTheme = AppTypography.build(scheme, brightness);

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      textTheme: textTheme,
      scaffoldBackgroundColor: scheme.surface,

      // ── AppBar ──
      appBarTheme: AppBarTheme(
        centerTitle: true,
        elevation: 0,
        scrolledUnderElevation: 1,
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        titleSpacing: AppSpacing.lg,
        actionsPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.xs,
          vertical: AppSpacing.none,
        ),
        toolbarHeight: 64,
      ),

      // ── Card（暗色下主色柔光晕替代硬投影）──
      cardTheme: CardThemeData(
        elevation: isDark ? 2 : 0.5,
        shadowColor: isDark ? scheme.primary.withValues(alpha: 0.22) : null,
        color: scheme.surfaceContainer,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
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
      ),

      // ── Input ──
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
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
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: 0,
        ),
      ),

      // ── FAB ──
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
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        elevation: 0,
        type: BottomNavigationBarType.fixed,
        backgroundColor: scheme.surface,
      ),

      // ── Dialog / Sheet（统一 28dp 圆角）──
      dialogTheme: DialogThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusXl),
        ),
        elevation: isDark ? 8 : 3,
        shadowColor: isDark ? scheme.primary.withValues(alpha: 0.18) : null,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(AppSpacing.radiusXl),
          ),
        ),
        elevation: isDark ? 8 : 3,
        shadowColor: isDark ? scheme.primary.withValues(alpha: 0.18) : null,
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

      // ── 图标 ──
      iconTheme: IconThemeData(color: scheme.onSurface, size: 24),
      primaryIconTheme: IconThemeData(color: scheme.onPrimary, size: 24),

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
          TargetPlatform.android: _PredictiveSlidePageTransitionsBuilder(),
          TargetPlatform.iOS: FadeThroughPageTransitionsBuilder(),
          TargetPlatform.macOS: FadeThroughPageTransitionsBuilder(),
          TargetPlatform.windows: FadeThroughPageTransitionsBuilder(),
          TargetPlatform.linux: FadeThroughPageTransitionsBuilder(),
        },
      ),
    );
  }
}

/// 主题模式 Provider。默认 [ThemeMode.dark]（暗色极光为主场），
/// 用户切换后写入 [SharedPreferences] 持久化，重启不再回退到暗色。
final themeProvider =
    NotifierProvider<ThemeNotifier, ThemeMode>(ThemeNotifier.new);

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

/// Android 专用页面过渡：**纯左右滑动**，保证系统「预测返回」（Predictive Back）
/// 手势下能看到上一页的滑动预览。
///
/// 内置的 [FadeThroughPageTransitionsBuilder]（淡入+微缩放）与 Android 默认的
/// Zoom 过渡都属于**不可逆位移**的过渡，会让边缘侧滑返回时看不到上一页预览而
/// 失效；[SharedAxisTransition] 虽为位移但仅用于 Chat 单路由。本实现用
/// [SlideTransition] 让进入/退出均沿 X 轴位移，完全可逆、可跟手预览。
class _PredictiveSlidePageTransitionsBuilder extends PageTransitionsBuilder {
  const _PredictiveSlidePageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return SlideTransition(
      position: Tween<Offset>(
        begin: const Offset(1, 0),
        end: Offset.zero,
      ).animate(animation),
      child: SlideTransition(
        position: Tween<Offset>(
          begin: Offset.zero,
          end: const Offset(-1 / 3, 0),
        ).animate(secondaryAnimation),
        child: child,
      ),
    );
  }
}
