import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/theme/app_colors.dart';
import 'package:nebula_flutter/core/theme/app_palette.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';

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

    test('copyWith 仅覆写给定字段', () {
      final overridden = AuroraColors.dark.copyWith(onDeep: Colors.red);
      expect(overridden.onDeep, Colors.red);
      expect(overridden.aurora, AppColors.aurora);
      expect(overridden.seedDeep, AppColors.seedDeep);
    });

    test('lerp t=0 返回自身、t=1 返回 other', () {
      final lerp0 = AuroraColors.dark.lerp(AuroraColors.light, 0)!;
      expect(lerp0.onDeep, AuroraColors.dark.onDeep);
      final lerp1 = AuroraColors.dark.lerp(AuroraColors.light, 1)!;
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
      final lerp0 = AuroraColors.dark.lerp(AuroraColors.light, 0)!;
      expect(lerp0.seed, AuroraColors.dark.seed);
      expect(lerp0.onAurora, AuroraColors.dark.onAurora);
      expect(lerp0.danger, AuroraColors.dark.danger);
      final lerp1 = AuroraColors.dark.lerp(AuroraColors.light, 1)!;
      expect(lerp1.seed, AuroraColors.light.seed);
      expect(lerp1.danger, AuroraColors.light.danger);
    });
  });
}
