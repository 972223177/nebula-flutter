import 'package:flutter/material.dart';

import 'package:nebula_flutter/core/theme/app_elevation.dart';
import 'package:nebula_flutter/core/theme/app_icon_size.dart';
import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';
import 'package:nebula_flutter/core/widgets/nebula_spring_effect.dart';

/// 主 CTA「新建」按钮（CTA-01）：36×36 极光渐变圆 + 弹簧回弹。
///
/// **设计意图**：
/// - 固定 36×36 circle，auroraGradient 渐变 + aurora 品牌色柔光晕，
///   配合 [NebulaSpringEffect] 实现物理弹簧按压缩放（0.95 ↔ 1.0）；
/// - `Icons.add` 20dp，`tooltip: '新建'`，`Semantics(button: true, label: '新建')`；
/// - **dumb 约束（D-13-03）**：不耦合 GoRouter / Riverpod，仅依赖 Theme 令牌。
///
/// **使用场景**：`home_page` AppBar actions 中的"新建"按钮。
/// 替换旧的 `_HomeCreateCta` 私有实现。
class NebulaPrimaryCta extends StatelessWidget {
  /// 点击回调。
  final VoidCallback onTap;

  const NebulaPrimaryCta({
    super.key,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final aurora = Theme.of(context).extension<AuroraColors>()!;
    return Padding(
      padding: const EdgeInsets.only(right: AppSpacing.sm),
      child: NebulaSpringEffect(
        onTap: onTap,
        child: Container(
          width: 36,
          height: 36,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            gradient: aurora.auroraGradient,
            shape: BoxShape.circle,
            boxShadow: AppElevation.glow(
              aurora.aurora,
              opacity: 0.4,
              blur: 14,
            ),
          ),
          child: Semantics(
            button: true,
            label: '新建',
            child: Tooltip(
              message: '新建',
              child: Icon(Icons.add, color: scheme.onPrimary, size: AppIconSize.sm),
            ),
          ),
        ),
      ),
    );
  }
}
