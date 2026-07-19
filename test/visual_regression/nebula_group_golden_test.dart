import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golden_toolkit/golden_toolkit.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/app_theme.dart';
import 'package:nebula_flutter/core/widgets/nebula_group.dart';
import 'package:nebula_flutter/core/widgets/nebula_list_tile.dart';

/// ─────────────────────────────────────────────────────────────────────────
/// VISREG-01 补充：NebulaGroup 分组容器视觉回归基线（Phase 14）。
///
/// 与 theme_golden_test.dart 同款路径方案（`../../docs/_ui_baseline/before-v2/`），
/// 锁死 NebulaGroup 的固有令牌：固定底色 surfaceContainerLow@0.4、外圆角
/// radiusMd、水平 margin lg。调用方迁移到 NebulaGroup 后，CI 像素 diff 能精确
/// 命中容器视觉变化。
/// ─────────────────────────────────────────────────────────────────────────

const Size _phone = Size(400, 800);

/// 暗/浅主题 + 固定手机视口包裹，统一给组件一个真实的 Theme 上下文。
Widget _gFrame({required Widget child, required ThemeData theme}) => MaterialApp(
      theme: theme,
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: Padding(
          padding: AppSpacing.page,
          child: child,
        ),
      ),
    );

/// 一组示意软分组 tile，供 golden 存档。
Widget _sampleTiles() => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < 3; i++)
          const NebulaListTile(
            isFirstInGroup: true,
            isLastInGroup: true,
            leading: Icon(Icons.person_outline),
            title: Text('联系人'),
            subtitle: Text('最后消息预览'),
            trailing: Text('12:30'),
          ),
      ],
    );

void main() {
  // golden_toolkit 配置：测试沙箱无网络，禁用 google_fonts 运行时拉取，
  // 使其从 pubspec 声明的 test/fonts/ stub 本地加载，锁定暗色主题令牌。
  GoldenToolkit.runWithConfiguration(
    () {
      setUpAll(() {
        GoogleFonts.config.allowRuntimeFetching = false;
      });

      testGoldens('nebula_group dark', (tester) async {
        await loadAppFonts();
        await tester.pumpWidgetBuilder(
          _gFrame(
            theme: AppTheme.dark,
            child: NebulaGroup(children: [_sampleTiles()]),
          ),
          surfaceSize: _phone,
        );
        await screenMatchesGolden(
          tester,
          '../../docs/_ui_baseline/before-v2/nebula_group_dark',
        );
      });

      testGoldens('nebula_group light', (tester) async {
        await loadAppFonts();
        await tester.pumpWidgetBuilder(
          _gFrame(
            theme: AppTheme.light,
            child: NebulaGroup(children: [_sampleTiles()]),
          ),
          surfaceSize: _phone,
        );
        await screenMatchesGolden(
          tester,
          '../../docs/_ui_baseline/before-v2/nebula_group_light',
        );
      });
    },
    config: GoldenToolkitConfiguration(
      defaultDevices: const [Device.phone],
    ),
  );
}
