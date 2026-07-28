import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/theme/app_colors.dart';
import 'package:nebula_flutter/core/theme/app_palette.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';

/// WCAG 相对亮度。
double _relativeLuminance(Color c) {
  final argb = c.toARGB32();
  double f(int v) {
    final s = v / 255.0;
    return s <= 0.03928 ? s / 12.92 : pow((s + 0.055) / 1.055, 2.4).toDouble();
  }

  final r = (argb >> 16) & 0xFF;
  final g = (argb >> 8) & 0xFF;
  final b = argb & 0xFF;
  return 0.2126 * f(r) + 0.7152 * f(g) + 0.0722 * f(b);
}

/// 两色对比度（WCAG）。
double _contrast(Color a, Color b) {
  final la = _relativeLuminance(a);
  final lb = _relativeLuminance(b);
  return (max(la, lb) + 0.05) / (min(la, lb) + 0.05);
}

void main() {
  group('AuroraColors', () {
    test('dark 由 AppColors 品牌令牌派生，未重复硬编码 hex', () {
      expect(AuroraColors.dark.seedDeep, AppColors.seedDeep);
      expect(AuroraColors.dark.aurora, AppColors.aurora);
      expect(AuroraColors.dark.onDeep, AppColors.onDeep);
      expect(AuroraColors.dark.onDeepMuted, AppColors.onDeepMuted);
      // onDeep == #FFFFFF
      expect(
        (AuroraColors.dark.onDeep.a * 255.0).round().clamp(0, 255),
        255,
      );
      expect(
        (AuroraColors.dark.onDeep.r * 255.0).round().clamp(0, 255),
        255,
      );
      expect(
        (AuroraColors.dark.onDeep.g * 255.0).round().clamp(0, 255),
        255,
      );
      expect(
        (AuroraColors.dark.onDeep.b * 255.0).round().clamp(0, 255),
        255,
      );
    });

    test('barrier 为带 alpha 的遮罩色（源自 Colors.black.withValues）', () {
      expect(
        (AuroraColors.dark.barrier.a * 255.0).round().clamp(0, 255),
        greaterThan(0),
      );
      expect(
        (AuroraColors.dark.barrier.a * 255.0).round().clamp(0, 255),
        lessThan(255),
      );
    });

    test('auroraGradient 为 aurora → seedDeep 线性渐变', () {
      final gradient = AuroraColors.dark.auroraGradient as LinearGradient;
      expect(gradient.colors.first, AppColors.aurora);
      expect(gradient.colors.last, AppColors.seedDeep);
    });

    test('bubbleGradient 两端明显色相差 + 明度差且不过亮、白字可达标', () {
      final gradient = AuroraColors.dark.bubbleGradient as LinearGradient;
      expect(gradient.colors.length, 2);
      final top = gradient.colors.first;
      final bottom = gradient.colors.last;
      // 起点：seed 向 seedDeep 沉 0.38 再向极光青绿 accent 偏移 0.15 的深靛紫
      expect(
        top,
        Color.lerp(
          Color.lerp(AppColors.seed, AppColors.seedDeep, 0.38),
          AppColors.aurora,
          0.15,
        ),
      );
      // 终点：seed 向 seedDeep 沉 0.72 的更深靛紫（底部 tail），明显亮于
      // seedDeep 背景、不融入；而非 seedDeep 本身。
      expect(
        bottom,
        Color.lerp(AppColors.seed, AppColors.seedDeep, 0.72),
      );
      expect(bottom, isNot(AppColors.seedDeep));
      // 两端须同时具备「色相（蓝紫→靛紫）+ 亮度（上亮下暗）」差，肉眼可辨；
      // 早期 lerp(seed,accent,0.2) 两端近乎同紫、无亮度差被判定为「纯紫平底」。
      expect(
        _contrast(top, bottom),
        greaterThanOrEqualTo(1.3),
        reason: '气泡渐变两端色相+亮度差应肉眼可辨（消除"渐变不明显"）',
      );
      // 不过亮：两端相对亮度均明显低于旧版亮蓝紫起点（lerp(seed,aurora,0.25)），
      // 更贴合 seedDeep 深紫极光场（消除"过亮"）。
      final oldBright = Color.lerp(AppColors.seed, AppColors.aurora, 0.25)!;
      expect(
        _relativeLuminance(top),
        lessThan(_relativeLuminance(oldBright)),
        reason: '新顶部不应比旧亮蓝紫更亮',
      );
      expect(
        _relativeLuminance(bottom),
        lessThan(_relativeLuminance(oldBright)),
      );
      // 底部仍明显亮于 seedDeep 背景，边界不融入
      expect(
        _relativeLuminance(bottom),
        greaterThan(_relativeLuminance(AppColors.seedDeep) * 2),
      );
      // 两端白字（bubbleText = onDeep 白）对比度均 ≥ 4.5:1（WCAG AA）
      for (final c in gradient.colors) {
        expect(
          _contrast(c, const Color(0xFFFFFFFF)),
          greaterThanOrEqualTo(4.5),
          reason: '气泡端点色相对白字对比度应达 WCAG AA',
        );
      }
    });

    test('bubbleText 为深底白字（明暗两态），非暗色近黑的 onPrimary', () {
      expect(AuroraColors.dark.bubbleText, AppColors.onDeep);
      expect(AuroraColors.light.bubbleText, AppColors.onDeep);
      // 暗色 onPrimary 实为近黑，验证二者确实不同（这正是改用 bubbleText 的原因）
      expect(
        AuroraColors.dark.bubbleText,
        isNot(AppColors.scheme(Brightness.dark).onPrimary),
      );
    });

    test('copyWith 仅覆写给定字段', () {
      final overridden = AuroraColors.dark.copyWith(onDeep: Colors.red);
      expect(overridden.onDeep, Colors.red);
      expect(overridden.aurora, AppColors.aurora);
      expect(overridden.seedDeep, AppColors.seedDeep);
    });

    test('lerp t=0 返回自身、t=1 返回 other', () {
      final lerp0 = AuroraColors.dark.lerp(AuroraColors.light, 0);
      expect(lerp0.onDeep, AuroraColors.dark.onDeep);
      final lerp1 = AuroraColors.dark.lerp(AuroraColors.light, 1);
      expect(lerp1.onDeep, AuroraColors.light.onDeep);
    });

    test('lerp other=null 返回自身', () {
      expect(AuroraColors.dark.lerp(null, 0.5), AuroraColors.dark);
    });

    test('dark 新增 6 字段均从 AppColors 品牌常量派生', () {
      expect(AuroraColors.dark.seed, AppColors.seed);
      expect(AuroraColors.dark.onAurora, AppColors.onAurora);
      expect(AuroraColors.dark.success, AppColors.success);
      expect(AuroraColors.dark.warning, AppColors.warning);
      expect(AuroraColors.dark.info, AppColors.info);
      expect(AuroraColors.dark.danger, AppColors.danger);
    });

    test('light 新增字段从 AppColors 品牌常量派生', () {
      expect(AuroraColors.light.seed, AppColors.seed);
      expect(AuroraColors.light.onAurora, AppColors.onAurora);
      expect(AuroraColors.light.success, AppColors.success);
      expect(AuroraColors.light.warning, AppColors.warning);
      expect(AuroraColors.light.info, AppColors.info);
      expect(AuroraColors.light.danger, AppColors.danger);
    });

    test('copyWith 可覆写新增 6 字段，现有字段不受影响', () {
      final overridden = AuroraColors.dark.copyWith(
        success: Colors.green,
        danger: Colors.red,
      );
      expect(overridden.success, Colors.green);
      expect(overridden.danger, Colors.red);
      // 未覆写字段保留原值
      expect(overridden.seedDeep, AuroraColors.dark.seedDeep);
      expect(overridden.seed, AppColors.seed);
    });

    test('fromPalette 从 AppPalette 正确映射新增字段', () {
      final fromPalette = AuroraColors.fromPalette(
        AppPalette.aurora,
        Brightness.dark,
      );
      expect(fromPalette.seed, AppColors.seed);
      expect(fromPalette.onAurora, AppColors.onAurora);
      expect(fromPalette.success, AppColors.success);
      expect(fromPalette.warning, AppColors.warning);
      expect(fromPalette.info, AppColors.info);
      expect(fromPalette.danger, AppColors.danger);
    });

    test('lerp t=0 返回自身、t=1 返回 other（含新增字段）', () {
      final lerp0 = AuroraColors.dark.lerp(AuroraColors.light, 0);
      expect(lerp0.seed, AuroraColors.dark.seed);
      expect(lerp0.onAurora, AuroraColors.dark.onAurora);
      expect(lerp0.danger, AuroraColors.dark.danger);
      final lerp1 = AuroraColors.dark.lerp(AuroraColors.light, 1);
      expect(lerp1.seed, AuroraColors.light.seed);
      expect(lerp1.danger, AuroraColors.light.danger);
    });
  });
}
