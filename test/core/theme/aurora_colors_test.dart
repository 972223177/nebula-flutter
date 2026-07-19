import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/theme/app_colors.dart';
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
  });
}
