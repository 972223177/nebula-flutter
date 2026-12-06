import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golden_toolkit/golden_toolkit.dart';

import 'package:nebula_flutter/core/theme/app_colors.dart';
import 'package:nebula_flutter/core/theme/app_palette.dart';
import 'package:nebula_flutter/core/theme/app_theme.dart';

/// sRGB 相对亮度（WCAG 标准公式）。
double _relativeLuminance(Color c) {
  // 本 Flutter 版本：Color.r/g/b 返回 0..1 的 double，无需再除 255。
  assert(c.r >= 0 && c.r <= 1, 'Color.r 应在 0..1 区间');
  assert(c.g >= 0 && c.g <= 1, 'Color.g 应在 0..1 区间');
  assert(c.b >= 0 && c.b <= 1, 'Color.b 应在 0..1 区间');
  final double r = c.r;
  final double g = c.g;
  final double b = c.b;

  // 线性化（sRGB gamma 解码）
  double linearize(double v) =>
      v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4).toDouble();

  final double lr = linearize(r);
  final double lg = linearize(g);
  final double lb = linearize(b);

  return 0.2126 * lr + 0.7152 * lg + 0.0722 * lb;
}

/// WCAG 对比度比 = (L1 + 0.05) / (L2 + 0.05)。
double contrastRatio(Color a, Color b) {
  final double l1 = _relativeLuminance(a);
  final double l2 = _relativeLuminance(b);
  final double lighter = max(l1, l2);
  final double darker = min(l1, l2);
  return (lighter + 0.05) / (darker + 0.05);
}

/// 先把半透明前景合成到实底上再算对比度。
///
/// 直接比较带 alpha 的颜色会忽略 alpha（`Color.r/g/b` 是未预乘的色值），
/// 从而高估对比度——`onDeepMuted` 这类 70% 白必须合成后才真实。
double contrastOn(Color fg, Color bg) =>
    contrastRatio(Color.alphaBlend(fg, bg), bg);

void main() {
  // loadAppFonts() 在 setUpAll 内、取用 AppTheme 之前执行：用本地 stub 字体
  // 替换 google_fonts 的网络拉取，使构造 ThemeData 在无网络下不抛异常。
  setUpAll(() async {
    await loadAppFonts();
  });

  // ── 暗色：实际渲染的深底组合（所有色板共享中性墨底 + 各自品牌深底）──
  for (final palette in AppPalette.values) {
    group('A11Y 暗色对比度 · ${palette.id}', () {
      test('主文本 onDeep 在页面底 background 上 ≥ 4.5', () {
        expect(
          contrastOn(palette.onDeep, palette.background),
          greaterThanOrEqualTo(4.5),
        );
      });

      test('主文本 onDeep 在品牌深底 seedDeep 上 ≥ 4.5', () {
        expect(
          contrastOn(palette.onDeep, palette.seedDeep),
          greaterThanOrEqualTo(4.5),
        );
      });

      test('次级文本 onDeepMuted 在 background 上 ≥ 3.0（含 alpha 合成）', () {
        expect(
          contrastOn(palette.onDeepMuted, palette.background),
          greaterThanOrEqualTo(3.0),
        );
      });

      test('强调色 accent 在 background 上 ≥ 4.5（文本可用）', () {
        expect(
          contrastOn(palette.accent, palette.background),
          greaterThanOrEqualTo(4.5),
        );
      });

      test('强调色 accent 在 background 上 ≥ 3.0（图标 / 非文本）', () {
        expect(
          contrastOn(palette.accent, palette.background),
          greaterThanOrEqualTo(3.0),
        );
      });

      test('强调色 accent 在品牌深底 seedDeep 上 ≥ 4.5', () {
        expect(
          contrastOn(palette.accent, palette.seedDeep),
          greaterThanOrEqualTo(4.5),
        );
      });

      test('onAccent 在 accent 实底上 ≥ 4.5（tertiary 文字 / 图标）', () {
        expect(
          contrastRatio(palette.onAccent, palette.accent),
          greaterThanOrEqualTo(4.5),
        );
      });
    });
  }

  // ── 亮色：light 模式走 stock M3 scheme，断言实际渲染的 scheme 组合 ──
  //
  // 注：light 下「onDeep 在 seedDeep 上」不是真实渲染组合（调用方一律
  // `isDark` 守卫后回落 scheme），强行要求 ≥4.5 需要改品牌色，故按真实
  // 渲染路径断言 scheme 语义对。
  for (final palette in AppPalette.values) {
    group('A11Y 亮色对比度 · ${palette.id}', () {
      testWidgets('scheme 关键语义色对比度达标', (tester) async {
        final scheme = AppTheme.fromPalette(Brightness.light, palette)
            .colorScheme;

        expect(
          contrastOn(scheme.onSurface, scheme.surface),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          contrastOn(scheme.onSurfaceVariant, scheme.surface),
          greaterThanOrEqualTo(3.0),
        );
        expect(
          contrastRatio(scheme.onPrimary, scheme.primary),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          contrastRatio(scheme.onTertiary, scheme.tertiary),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          contrastRatio(scheme.onError, scheme.error),
          greaterThanOrEqualTo(4.5),
        );
      });
    });
  }

  group('A11Y-03 品牌默认值（aurora）历史断言保持', () {
    testWidgets('onAurora 在 aurora 前景上 ≥ 4.5 (tertiary 文字/图标)', (
      tester,
    ) async {
      expect(
        contrastRatio(AppColors.onAurora, AppColors.aurora),
        greaterThanOrEqualTo(4.5),
      );
    });

    testWidgets('AppTheme.dark colorScheme 关键对比度', (tester) async {
      final scheme = AppTheme.dark.colorScheme;

      expect(
        contrastRatio(scheme.onSurface, scheme.surfaceContainer),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        contrastRatio(scheme.onSurfaceVariant, scheme.surfaceContainer),
        greaterThanOrEqualTo(3.0),
      );
      expect(
        contrastRatio(scheme.error, scheme.surfaceContainer),
        greaterThanOrEqualTo(4.5),
      );
    });
  });
}
