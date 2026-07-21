import 'package:flutter/material.dart';

/// 动效令牌 — M3 Expressive 节奏 + spring 微交互。
///
/// 所有时长 / 曲线集中于此，组件层通过 [Duration]/[Curve] 引用，
/// 禁止在 widget 内硬编码 magic number 时长或曲线。
abstract final class AppMotion {
  // ── 时长（毫秒）──
  static const Duration fast = Duration(milliseconds: 150);
  static const Duration medium = Duration(milliseconds: 250);
  static const Duration slow = Duration(milliseconds: 400);
  static const Duration emphasized = Duration(milliseconds: 500);

  // ── 曲线 ──
  static const Curve standard = Curves.easeInOutCubicEmphasized;
  static const Curve decelerate = Curves.easeOutCubic;
  static const Curve accelerate = Curves.easeInCubic;
  static const Curve spring = Curves.elasticOut;

  /// 物理弹簧参数 — CTA 按压回弹（D-15-01）。
  /// mass:1, stiffness:400, damping:28 → 阻尼比 ~0.7，轻微 overshoot。
  static const SpringDescription defaultSpring = SpringDescription(
    mass: 1,
    stiffness: 400,
    damping: 28,
  );

  /// 列表项 stagger 间隔。
  static const Duration staggerStep = Duration(milliseconds: 30);

  /// 第 [index] 个列表项的 stagger 进入延迟。
  static Duration staggerDelay(int index) => staggerStep * index;
}
