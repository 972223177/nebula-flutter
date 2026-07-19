import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golden_toolkit/golden_toolkit.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:nebula_flutter/core/theme/app_theme.dart';
import 'package:nebula_flutter/core/widgets/nebula_icon_cta.dart';
import 'package:nebula_flutter/core/widgets/nebula_primary_cta.dart';

/// ─────────────────────────────────────────────────────────────────────────
/// VISREG-01 (CTA)：CTA 组件视觉回归基线。
///
/// 覆盖 NebulaPrimaryCta（dark/light）和 NebulaIconCta（active/disabled）
/// 的暗色/浅色视觉状态，锁死极光渐变 + glow + 各状态视觉一致性。
/// 发送中状态因 CircularProgressIndicator 无限动画不兼容 pumpAndSettle 跳过；
/// 该状态已有 7 项 CTA widget 单测覆盖。
/// ─────────────────────────────────────────────────────────────────────────

const Size _phone = Size(400, 800);

void _noop() {} // const-safe golden placeholder for onTap

/// 暗/浅主题 + 固定手机视口包裹。
Widget _gFrame({required Widget child, required ThemeData theme}) => MaterialApp(
      theme: theme,
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: Center(child: child),
      ),
    );

void main() {
  GoldenToolkit.runWithConfiguration(
    () {
      setUpAll(() {
        GoogleFonts.config.allowRuntimeFetching = false;
      });

      testGoldens('nebula_primary_cta dark', (tester) async {
        await loadAppFonts();
        await tester.pumpWidgetBuilder(
          _gFrame(
            theme: AppTheme.dark,
            child: const Padding(
              padding: EdgeInsets.all(16),
              child: NebulaPrimaryCta(onTap: _noop),
            ),
          ),
          surfaceSize: _phone,
        );
        await screenMatchesGolden(
          tester,
          '../../docs/_ui_baseline/before-v2/nebula_primary_cta_dark',
        );
      });

      testGoldens('nebula_primary_cta light', (tester) async {
        await loadAppFonts();
        await tester.pumpWidgetBuilder(
          _gFrame(
            theme: AppTheme.light,
            child: const Padding(
              padding: EdgeInsets.all(16),
              child: NebulaPrimaryCta(onTap: _noop),
            ),
          ),
          surfaceSize: _phone,
        );
        await screenMatchesGolden(
          tester,
          '../../docs/_ui_baseline/before-v2/nebula_primary_cta_light',
        );
      });

      testGoldens('nebula_icon_cta active dark', (tester) async {
        await loadAppFonts();
        await tester.pumpWidgetBuilder(
          _gFrame(
            theme: AppTheme.dark,
            child: const Padding(
              padding: EdgeInsets.all(16),
              child: NebulaIconCta(
                icon: Icons.send_rounded,
                onTap: _noop,
                enabled: true,
              ),
            ),
          ),
          surfaceSize: _phone,
        );
        await screenMatchesGolden(
          tester,
          '../../docs/_ui_baseline/before-v2/nebula_icon_cta_active_dark',
        );
      });

      testGoldens('nebula_icon_cta disabled dark', (tester) async {
        await loadAppFonts();
        await tester.pumpWidgetBuilder(
          _gFrame(
            theme: AppTheme.dark,
            child: const Padding(
              padding: EdgeInsets.all(16),
              child: NebulaIconCta(
                icon: Icons.send_rounded,
                onTap: _noop,
                enabled: false,
              ),
            ),
          ),
          surfaceSize: _phone,
        );
        await screenMatchesGolden(
          tester,
          '../../docs/_ui_baseline/before-v2/nebula_icon_cta_disabled_dark',
        );
      });
    },
    config: GoldenToolkitConfiguration(
      defaultDevices: const [Device.phone],
    ),
  );
}
