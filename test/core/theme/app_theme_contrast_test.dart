import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golden_toolkit/golden_toolkit.dart';

import 'package:nebula_flutter/core/theme/app_colors.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';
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

void main() {
  // loadAppFonts() 在 setUpAll 内、取用 AppTheme.dark 之前执行：用本地
  // stub 字体替换 google_fonts 的真实网络拉取，使 AppTheme.dark
  // （含 AppTypography.build 字体请求）在无网络下可构造而不抛异常。
  setUpAll(() async {
    await loadAppFonts();
  });

  group('A11Y-03 aurora-on-dark 对比度 (seedDeep #1A1545)', () {
    // 通过 ThemeExtension 取色，证明下游经 extension 取色也达标。
    final a = AuroraColors.dark;

    testWidgets('onDeep 在 seedDeep 背景上 (标题/正文) ≥ 4.5', (tester) async {
      expect(contrastRatio(a.onDeep, a.seedDeep), greaterThanOrEqualTo(4.5));
    });

    testWidgets('onDeepMuted 在 seedDeep 背景上 (次级文本) ≥ 3.0',
        (tester) async {
      expect(contrastRatio(a.onDeepMuted, a.seedDeep),
          greaterThanOrEqualTo(3.0));
    });

    testWidgets('aurora 在 seedDeep 背景上 (标题/正文) ≥ 4.5', (tester) async {
      expect(contrastRatio(a.aurora, a.seedDeep), greaterThanOrEqualTo(4.5));
    });

    testWidgets('aurora 在 seedDeep 背景上 (非文本/图标) ≥ 3.0',
        (tester) async {
      expect(contrastRatio(a.aurora, a.seedDeep), greaterThanOrEqualTo(3.0));
    });

    testWidgets('onAurora 在 aurora 前景上 ≥ 4.5 (tertiary 文字/图标)',
        (tester) async {
      expect(
        contrastRatio(AppColors.onAurora, AppColors.aurora),
        greaterThanOrEqualTo(4.5),
      );
    });
  });

  group('A11Y-03 AppTheme.dark colorScheme 关键对比度', () {
    testWidgets('onSurface vs surfaceContainer ≥ 4.5 (正文)', (tester) async {
      final scheme = AppTheme.dark.colorScheme;
      expect(contrastRatio(scheme.onSurface, scheme.surfaceContainer),
          greaterThanOrEqualTo(4.5));
    });

    testWidgets('onSurfaceVariant vs surfaceContainer ≥ 3.0 (次级)',
        (tester) async {
      final scheme = AppTheme.dark.colorScheme;
      expect(contrastRatio(scheme.onSurfaceVariant, scheme.surfaceContainer),
          greaterThanOrEqualTo(3.0));
    });

    testWidgets('onPrimary vs primary ≥ 4.5', (tester) async {
      final scheme = AppTheme.dark.colorScheme;
      expect(contrastRatio(scheme.onPrimary, scheme.primary),
          greaterThanOrEqualTo(4.5));
    });

    testWidgets('onTertiary vs tertiary ≥ 4.5', (tester) async {
      final scheme = AppTheme.dark.colorScheme;
      expect(contrastRatio(scheme.onTertiary, scheme.tertiary),
          greaterThanOrEqualTo(4.5));
    });

    testWidgets('error vs surfaceContainer ≥ 4.5', (tester) async {
      final scheme = AppTheme.dark.colorScheme;
      expect(contrastRatio(scheme.error, scheme.surfaceContainer),
          greaterThanOrEqualTo(4.5));
    });

    testWidgets('onError vs error ≥ 4.5', (tester) async {
      final scheme = AppTheme.dark.colorScheme;
      expect(contrastRatio(scheme.onError, scheme.error),
          greaterThanOrEqualTo(4.5));
    });
  });
}
