import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golden_toolkit/golden_toolkit.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:nebula_flutter/core/theme/app_theme.dart';
import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/app_input_variant.dart';
import 'package:nebula_flutter/core/widgets/nebula_list_tile.dart';
import 'package:nebula_flutter/features/chat/ui/chat_input_bar.dart';
import 'package:nebula_flutter/features/ai_assistant/ui/widgets/ai_input_bar.dart';

/// ─────────────────────────────────────────────────────────────────────────
/// VISREG-01：组件级视觉回归基线（before-v2）。
///
/// 目标：锁死暗色极光主场的 THEME tokens，但**直接渲染真实专属组件**，
/// 而非 Phase 12 初版「代表性占位子树」（AppBar/NavigationBar/Card/ListTile
/// 拼的假页）。这把视觉回归锚定到真实组件，确保后续 Phase 改动令牌 / 取色
/// 时 CI 像素 diff 能精确命中真实组件（ChatInputBar / AiInputBar /
/// NebulaListTile / AppInputVariant.authDark）。
///
/// 选哪些组件（plan B，详见 .planning/phases/12-theme/12-05-SUMMARY.md）：
/// - 自包含、仅需 Theme + MediaQuery，无需 Riverpod provider / 本地 DB / 网络，
///   在 widget 沙箱可稳定渲染；
/// - 高风险、独占令牌：seedDeep 底 / AppElevation.glow 柔光晕 / auroraGradient
///   激活渐变 / authDark 下划线变体 / surfaceContainer* 填充等。
///
/// 暂未纳入（非自包含或私有，留待对应 Phase 抽提后补）：
/// - `_AuroraTabPill`（home_page 私有 → Phase 13-02 NebulaNavigationBar 抽出后）
/// - `OomBanner`（ConsumerWidget，需 oomMonitorProvider override → Phase 10/WRAPUP）
/// ─────────────────────────────────────────────────────────────────────────

const Size _phone = Size(400, 800);

/// 暗/浅主题 + 固定手机视口包裹，统一给组件一个真实的 Theme 上下文。
Widget _frame(Widget child, {ThemeData? theme}) => MaterialApp(
      theme: theme ?? AppTheme.dark,
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: Padding(
          padding: AppSpacing.page,
          child: child,
        ),
      ),
    );

/// 一组软分组 NebulaListTile（首/中/末圆角 + 分组底色），覆盖圆角令牌。
Widget _listTiles(Brightness brightness) {
  final scheme = (brightness == Brightness.dark ? AppTheme.dark : AppTheme.light)
      .colorScheme;
  final groupColor = scheme.surfaceContainerLow.withValues(alpha: 0.5);
  return Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (var i = 0; i < 3; i++)
        NebulaListTile(
          isFirstInGroup: i == 0,
          isLastInGroup: i == 2,
          groupColor: groupColor,
          leading: const Icon(Icons.person_outline),
          title: Text('联系人 $i'),
          subtitle: Text('最后消息预览 $i'),
          trailing: const Text('12:30'),
        ),
    ],
  );
}

/// auth 场景暗色输入框变体（filled:false + 下划线 + focus primary 2dp）。
Widget _authInput() {
  final scheme = AppTheme.dark.colorScheme;
  return Theme(
    data: AppTheme.dark.copyWith(
      inputDecorationTheme: AppInputVariant.authDark(scheme),
    ),
    child: const TextField(
      decoration: InputDecoration(
        labelText: '用户名',
        hintText: '请输入用户名',
      ),
    ),
  );
}

void main() {
  // golden_toolkit 配置：测试沙箱无网络，禁用 google_fonts 运行时拉取，
  // 使其从 pubspec 声明的 test/fonts/ stub（SpaceGrotesk-Regular.ttf /
  // Manrope-Regular.ttf，以 Roboto glyph 作确定性替代）本地加载，不再触发
  // 网络。golden 基线因此锁定暗色主题令牌（颜色/圆角/排版结构），字体 glyph
  // 以确定性 stub 渲染——VISREG-01 锁主题令牌而非具体字体字形。
  GoldenToolkit.runWithConfiguration(
    () {
      setUpAll(() {
        GoogleFonts.config.allowRuntimeFetching = false;
      });

      // ── ChatInputBar：暗/浅 + 激活态（active 渐变发送按钮 + 柔光晕）──
      testGoldens('chat_input_bar dark', (tester) async {
        await loadAppFonts();
        await tester.pumpWidgetBuilder(
          _frame(
            ChatInputBar(
              onSend: (_) async {},
              aiAvailable: true,
              onAiTap: () {},
            ),
            theme: AppTheme.dark,
          ),
          surfaceSize: _phone,
        );
        await screenMatchesGolden(
          tester,
          '../../docs/_ui_baseline/before-v2/chat_input_bar_dark',
        );
      });

      testGoldens('chat_input_bar light', (tester) async {
        await loadAppFonts();
        await tester.pumpWidgetBuilder(
          _frame(
            ChatInputBar(
              onSend: (_) async {},
              aiAvailable: true,
              onAiTap: () {},
            ),
            theme: AppTheme.light,
          ),
          surfaceSize: _phone,
        );
        await screenMatchesGolden(
          tester,
          '../../docs/_ui_baseline/before-v2/chat_input_bar_light',
        );
      });

      testGoldens('chat_input_bar active dark', (tester) async {
        await loadAppFonts();
        await tester.pumpWidgetBuilder(
          _frame(
            ChatInputBar(
              onSend: (_) async {},
              aiAvailable: true,
              onAiTap: () {},
            ),
            theme: AppTheme.dark,
          ),
          surfaceSize: _phone,
        );
        // 触发激活态：输入文本 → _hasText=true → 极光渐变发送按钮 + aurora 柔光晕。
        await tester.enterText(find.byType(TextField), '你好 Nebula');
        await tester.pumpAndSettle();
        await screenMatchesGolden(
          tester,
          '../../docs/_ui_baseline/before-v2/chat_input_bar_active_dark',
        );
      });

      // ── AiInputBar：暗/浅 ──
      testGoldens('ai_input_bar dark', (tester) async {
        await loadAppFonts();
        await tester.pumpWidgetBuilder(
          _frame(
            AiInputBar(onSend: (_) async {}),
            theme: AppTheme.dark,
          ),
          surfaceSize: _phone,
        );
        await screenMatchesGolden(
          tester,
          '../../docs/_ui_baseline/before-v2/ai_input_bar_dark',
        );
      });

      testGoldens('ai_input_bar light', (tester) async {
        await loadAppFonts();
        await tester.pumpWidgetBuilder(
          _frame(
            AiInputBar(onSend: (_) async {}),
            theme: AppTheme.light,
          ),
          surfaceSize: _phone,
        );
        await screenMatchesGolden(
          tester,
          '../../docs/_ui_baseline/before-v2/ai_input_bar_light',
        );
      });

      // ── NebulaListTile 软分组：暗/浅 ──
      testGoldens('nebula_list_tile dark', (tester) async {
        await loadAppFonts();
        await tester.pumpWidgetBuilder(
          _frame(_listTiles(Brightness.dark), theme: AppTheme.dark),
          surfaceSize: _phone,
        );
        await screenMatchesGolden(
          tester,
          '../../docs/_ui_baseline/before-v2/nebula_list_tile_dark',
        );
      });

      testGoldens('nebula_list_tile light', (tester) async {
        await loadAppFonts();
        await tester.pumpWidgetBuilder(
          _frame(_listTiles(Brightness.light), theme: AppTheme.light),
          surfaceSize: _phone,
        );
        await screenMatchesGolden(
          tester,
          '../../docs/_ui_baseline/before-v2/nebula_list_tile_light',
        );
      });

      // ── AppInputVariant.authDark：暗色下划线变体（light 走基线，不单测）──
      testGoldens('auth_input dark', (tester) async {
        await loadAppFonts();
        await tester.pumpWidgetBuilder(
          _frame(_authInput(), theme: AppTheme.dark),
          surfaceSize: _phone,
        );
        await screenMatchesGolden(
          tester,
          '../../docs/_ui_baseline/before-v2/auth_input_dark',
        );
      });
    },
    config: GoldenToolkitConfiguration(
      defaultDevices: const <Device>[Device.phone],
    ),
  );
}
