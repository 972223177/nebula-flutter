import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golden_toolkit/golden_toolkit.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:nebula_flutter/core/theme/app_colors.dart';
import 'package:nebula_flutter/core/theme/app_theme.dart';
import 'package:nebula_flutter/core/widgets/aurora_orbit_glyph.dart';
import 'package:nebula_flutter/core/widgets/loading_barrier.dart';
import 'package:nebula_flutter/core/widgets/nebula_app_bar.dart';
import 'package:nebula_flutter/core/widgets/nebula_chat_banner.dart';

const Size _phone = Size(400, 800);

Widget _gFrame({required Widget child, required ThemeData theme}) => MaterialApp(
      theme: theme,
      debugShowCheckedModeBanner: false,
      home: Scaffold(body: Center(child: child)),
    );

void main() {
  GoldenToolkit.runWithConfiguration(
    () {
      setUpAll(() {
        GoogleFonts.config.allowRuntimeFetching = false;
      });

      // ── Group 1: NebulaChatBanner（4 类型 × 2 亮度 = 8） ──

      testGoldens('nebula_chat_banner_sync_error_dark', (tester) async {
        await loadAppFonts();
        await tester.pumpWidgetBuilder(
          _gFrame(
            theme: AppTheme.dark,
            child: const NebulaChatBanner.banner(
              type: ChatBannerType.syncError,
              message: '同步失败',
              onRetry: _noop,
            ),
          ),
          surfaceSize: _phone,
        );
        await screenMatchesGolden(
          tester,
          '../../docs/_ui_baseline/after-v2/nebula_chat_banner_sync_error_dark',
        );
      });

      testGoldens('nebula_chat_banner_sync_error_light', (tester) async {
        await loadAppFonts();
        await tester.pumpWidgetBuilder(
          _gFrame(
            theme: AppTheme.light,
            child: const NebulaChatBanner.banner(
              type: ChatBannerType.syncError,
              message: '同步失败',
              onRetry: _noop,
            ),
          ),
          surfaceSize: _phone,
        );
        await screenMatchesGolden(
          tester,
          '../../docs/_ui_baseline/after-v2/nebula_chat_banner_sync_error_light',
        );
      });

      testGoldens('nebula_chat_banner_error_dark', (tester) async {
        await loadAppFonts();
        await tester.pumpWidgetBuilder(
          _gFrame(
            theme: AppTheme.dark,
            child: const NebulaChatBanner.banner(
              type: ChatBannerType.error,
              message: '加载失败',
              onRetry: _noop,
            ),
          ),
          surfaceSize: _phone,
        );
        await screenMatchesGolden(
          tester,
          '../../docs/_ui_baseline/after-v2/nebula_chat_banner_error_dark',
        );
      });

      testGoldens('nebula_chat_banner_error_light', (tester) async {
        await loadAppFonts();
        await tester.pumpWidgetBuilder(
          _gFrame(
            theme: AppTheme.light,
            child: const NebulaChatBanner.banner(
              type: ChatBannerType.error,
              message: '加载失败',
              onRetry: _noop,
            ),
          ),
          surfaceSize: _phone,
        );
        await screenMatchesGolden(
          tester,
          '../../docs/_ui_baseline/after-v2/nebula_chat_banner_error_light',
        );
      });

      testGoldens('nebula_chat_banner_oom_dark', (tester) async {
        await loadAppFonts();
        await tester.pumpWidgetBuilder(
          _gFrame(
            theme: AppTheme.dark,
            child: const NebulaChatBanner.banner(
              type: ChatBannerType.oom,
              message: '内存严重不足，建议释放',
              onDismiss: _noop,
              onRecover: _noop,
            ),
          ),
          surfaceSize: _phone,
        );
        await screenMatchesGolden(
          tester,
          '../../docs/_ui_baseline/after-v2/nebula_chat_banner_oom_dark',
        );
      });

      testGoldens('nebula_chat_banner_oom_light', (tester) async {
        await loadAppFonts();
        await tester.pumpWidgetBuilder(
          _gFrame(
            theme: AppTheme.light,
            child: const NebulaChatBanner.banner(
              type: ChatBannerType.oom,
              message: '内存严重不足，建议释放',
              onDismiss: _noop,
              onRecover: _noop,
            ),
          ),
          surfaceSize: _phone,
        );
        await screenMatchesGolden(
          tester,
          '../../docs/_ui_baseline/after-v2/nebula_chat_banner_oom_light',
        );
      });

      // ── Group 2: LoadingBarrier error state（2 亮度 = 2） ──
      // LoadingBarrier 使用 error 状态而非 loading 状态（CircularProgressIndicator
      // 无限动画导致 pumpAndSettle 超时）。error 状态有静态 icon + 重试按钮。

      testGoldens('loading_barrier_error_dark', (tester) async {
        await loadAppFonts();
        await tester.pumpWidgetBuilder(
          _gFrame(
            theme: AppTheme.dark,
            child: const LoadingBarrier(
              isLoading: false,
              isError: true,
              message: '加载失败',
              onRetry: _noop,
              child: SizedBox(width: 200, height: 200),
            ),
          ),
          surfaceSize: _phone,
        );
        await screenMatchesGolden(
          tester,
          '../../docs/_ui_baseline/after-v2/loading_barrier_error_dark',
        );
      });

      testGoldens('loading_barrier_error_light', (tester) async {
        await loadAppFonts();
        await tester.pumpWidgetBuilder(
          _gFrame(
            theme: AppTheme.light,
            child: const LoadingBarrier(
              isLoading: false,
              isError: true,
              message: '加载失败',
              onRetry: _noop,
              child: SizedBox(width: 200, height: 200),
            ),
          ),
          surfaceSize: _phone,
        );
        await screenMatchesGolden(
          tester,
          '../../docs/_ui_baseline/after-v2/loading_barrier_error_light',
        );
      });

      // ── Group 3: NebulaAppBar（2 亮度 = 2） ──

      testGoldens('nebula_app_bar_dark', (tester) async {
        await loadAppFonts();
        await tester.pumpWidgetBuilder(
          MaterialApp(
            theme: AppTheme.dark,
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              appBar: NebulaAppBar(
                titleText: '标题',
                actions: [
                  IconButton(
                    icon: const Icon(Icons.settings),
                    onPressed: _noop,
                  ),
                ],
              ),
              body: const Center(child: Text('content')),
            ),
          ),
          surfaceSize: _phone,
        );
        await screenMatchesGolden(
          tester,
          '../../docs/_ui_baseline/after-v2/nebula_app_bar_dark',
        );
      });

      testGoldens('nebula_app_bar_light', (tester) async {
        await loadAppFonts();
        await tester.pumpWidgetBuilder(
          MaterialApp(
            theme: AppTheme.light,
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              appBar: NebulaAppBar(
                titleText: '标题',
                actions: [
                  IconButton(
                    icon: const Icon(Icons.settings),
                    onPressed: _noop,
                  ),
                ],
              ),
              body: const Center(child: Text('content')),
            ),
          ),
          surfaceSize: _phone,
        );
        await screenMatchesGolden(
          tester,
          '../../docs/_ui_baseline/after-v2/nebula_app_bar_light',
        );
      });

      // ── Group 4: AuroraOrbitGlyph（2 亮度 = 2） ──

      testGoldens('aurora_orbit_glyph_dark', (tester) async {
        await loadAppFonts();
        await tester.pumpWidgetBuilder(
          _gFrame(
            theme: AppTheme.dark,
            child: const AuroraOrbitGlyph(
              size: 72,
              indigo: AppColors.seed,
              aurora: AppColors.aurora,
            ),
          ),
          surfaceSize: _phone,
        );
        await screenMatchesGolden(
          tester,
          '../../docs/_ui_baseline/after-v2/aurora_orbit_glyph_dark',
        );
      });

      testGoldens('aurora_orbit_glyph_light', (tester) async {
        await loadAppFonts();
        await tester.pumpWidgetBuilder(
          _gFrame(
            theme: AppTheme.light,
            child: const AuroraOrbitGlyph(
              size: 72,
              indigo: AppColors.seed,
              aurora: AppColors.aurora,
            ),
          ),
          surfaceSize: _phone,
        );
        await screenMatchesGolden(
          tester,
          '../../docs/_ui_baseline/after-v2/aurora_orbit_glyph_light',
        );
      });
    },
    config: GoldenToolkitConfiguration(
      defaultDevices: [Device.phone],
    ),
  );
}

void _noop() {}
