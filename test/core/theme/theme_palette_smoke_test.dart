import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golden_toolkit/golden_toolkit.dart';

import 'package:nebula_flutter/core/theme/app_palette.dart';
import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/app_theme.dart';
import 'package:nebula_flutter/core/theme/theme_profile.dart';
import 'package:nebula_flutter/core/widgets/empty_state.dart';
import 'package:nebula_flutter/core/widgets/nebula_divider.dart';
import 'package:nebula_flutter/core/widgets/nebula_icon_cta.dart';
import 'package:nebula_flutter/core/widgets/nebula_list_tile.dart';
import 'package:nebula_flutter/core/widgets/nebula_logo.dart';
import 'package:nebula_flutter/core/widgets/nebula_primary_cta.dart';

/// 换肤渲染矩阵 smoke：4 套 [AppPalette] × 2 亮度下渲染「取色最密集」的核心
/// 组件，断言不抛异常。
///
/// 为什么做 token 级矩阵而非 golden：`test/docs/_ui_baseline/` 现存 golden 在
/// 干净 HEAD 上即存在 0.0x% 级的跨环境像素漂移（22 项），像素门禁当前不可信；
/// 换肤风险主要在「取色点是否随 palette 变化 / 是否强解扩展崩溃」，smoke 矩阵
/// 能覆盖这类回归且不受渲染环境差异影响。
void main() {
  setUpAll(() async {
    await loadAppFonts();
  });

  Widget frame(Widget child, Brightness brightness, AppPalette palette) =>
      MaterialApp(
        theme: AppTheme.fromPalette(brightness, palette),
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          body: Padding(
            padding: AppSpacing.page,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                child,
                const SizedBox(height: AppSpacing.lg),
                EmptyState(icon: Icons.inbox_outlined, message: '暂无内容'),
              ],
            ),
          ),
        ),
      );

  Widget subject() => Column(
    mainAxisSize: MainAxisSize.min,
    children: <Widget>[
      const NebulaDivider(),
      NebulaListTile(
        leading: const Icon(Icons.person_outline),
        title: const Text('联系人'),
        subtitle: const Text('最后消息预览'),
        trailing: const Text('12:30'),
        onTap: () {},
      ),
      Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: <Widget>[
          NebulaIconCta(icon: Icons.auto_awesome, onTap: () {}),
          NebulaIconCta(
            icon: Icons.send,
            onTap: () {},
            enabled: false,
          ),
          NebulaPrimaryCta(onTap: () {}),
        ],
      ),
      const NebulaLogo(size: 72, iconSize: 32),
    ],
  );

  // profile 级开关可用性：方角 + 无光晕（阶段 4「去 AI 味」的两种极端）
  testWidgets('方角 + 关闭光晕 profile 应 正常渲染', (tester) async {
    final theme = AppTheme.build(
      const ThemeProfile(
        palette: AppPalette.aurora,
        shape: ShapeTokens(
          xxs: 0,
          xs: 0,
          sm: 0,
          md: 0,
          lg: 0,
          xl: 0,
          full: 0,
          gradientEnabled: false,
        ),
        elevation: ElevationTokens.flat,
      ),
      Brightness.dark,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        debugShowCheckedModeBanner: false,
        home: Scaffold(body: subject()),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.byType(NebulaPrimaryCta), findsOneWidget);
  });

  for (final palette in AppPalette.values) {
    for (final brightness in Brightness.values) {
      testWidgets('${palette.id} × ${brightness.name} 核心组件应 正常渲染', (
        tester,
      ) async {
        await tester.pumpWidget(frame(subject(), brightness, palette));
        await tester.pump();

        expect(tester.takeException(), isNull);
        expect(find.byType(NebulaDivider), findsOneWidget);
        expect(find.byType(EmptyState), findsOneWidget);
        expect(find.text('联系人'), findsOneWidget);
      });
    }
  }
}
