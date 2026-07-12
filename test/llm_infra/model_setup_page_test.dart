import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:nebula_flutter/core/services/llm/llm_capability.dart';
import 'package:nebula_flutter/core/services/llm/llm_providers.dart';
import 'package:nebula_flutter/core/services/platform_capability/platform_capability_detector.dart';
import 'package:nebula_flutter/features/ai/providers/model_setup_notifier.dart';
import 'package:nebula_flutter/features/ai/ui/model_setup_page.dart';

/// 假检测器：固定返回指定 [LlmCapability]，不触碰真实原生采集。
class _FakeDetector extends PlatformCapabilityDetector {
  final LlmCapability result;
  _FakeDetector(this.result);

  @override
  Future<LlmCapability> detect() async => result;

  @override
  void invalidateCache() {}
}

/// 假 Notifier：构造即落定 Unavailable（绕过真实探测），用于测试降级页渲染。
class _FakeUnavailableNotifier extends ModelSetupNotifier {
  @override
  ModelSetupState build() => const ModelSetupUnavailable('llamadart 原生运行时加载失败：X');
}

/// 假 Notifier：构造即落定 Checking（绕过真实探测），用于验证加载态。
class _FakeCheckingNotifier extends ModelSetupNotifier {
  @override
  ModelSetupState build() => const ModelSetupChecking();
}

/// 最小测试路由：仅挂 ModelSetupPage。
final _router = GoRouter(
  initialLocation: '/model-setup',
  routes: [
    GoRoute(
      path: '/model-setup',
      builder: (_, _) => const ModelSetupPage(),
    ),
  ],
);

/// 渲染 [ModelSetupPage] 的辅助方法。
Future<void> pumpPage(
  WidgetTester tester, {
  required PlatformCapabilityDetector detector,
  ModelSetupNotifier Function()? notifierFactory,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        platformCapabilityDetectorProvider.overrideWithValue(detector),
        if (notifierFactory != null)
          modelSetupNotifierProvider.overrideWith(notifierFactory),
      ],
      child: MaterialApp.router(
        theme: ThemeData.light(useMaterial3: true),
        routerConfig: _router,
      ),
    ),
  );
  // 让 Notifier 的异步检测落定。
  await tester.pumpAndSettle();
}

void main() {
  group('ModelSetupPage 三态渲染', () {
    testWidgets('Unsupported 状态 应渲染 设备不支持文案与具体原因',
        (tester) async {
      await pumpPage(
        tester,
        detector: _FakeDetector(
          const LlmUnsupported(
            '需要 Metal GPU 或 Android Vulkan 1.1+，且至少 4GB 内存',
          ),
        ),
      );

      expect(find.text('您的设备暂不支持 AI 功能'), findsOneWidget);
      expect(
        find.text(
          '您的设备暂不支持此功能：需要 Metal GPU 或 Android Vulkan 1.1+，且至少 4GB 内存',
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          'AI 功能在设备本地运行，无需联网即可使用。当前设备不满足最低运行条件，后续版本可能支持更多设备。',
        ),
        findsOneWidget,
      );
    });

    testWidgets('检测中 (Initial/Checking) 状态 应渲染 加载指示器',
        (tester) async {
      // 假 Notifier：构造即落定 Checking（绕过真实异步检测），验证加载态。
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            modelSetupNotifierProvider
                .overrideWith(() => _FakeCheckingNotifier()),
          ],
          child: MaterialApp.router(
            theme: ThemeData.light(useMaterial3: true),
            routerConfig: _router,
          ),
        ),
      );
      await tester.pump();

      expect(find.byType(CircularProgressIndicator), findsWidgets);
    });

    testWidgets('Unavailable 状态 应渲染 暂时不可用文案与重试检测按钮',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            modelSetupNotifierProvider
                .overrideWith(() => _FakeUnavailableNotifier()),
          ],
          child: MaterialApp.router(
            theme: ThemeData.light(useMaterial3: true),
            routerConfig: _router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('AI 功能暂时不可用'), findsOneWidget);
      expect(
        find.text('AI 推理引擎加载失败，或设备上暂无可用模型文件。'),
        findsOneWidget,
      );
      expect(find.widgetWithText(FilledButton, '重试检测'), findsOneWidget);
      // 返回入口为 AppBar 的 BackButton（图标），非内容区 OutlinedButton。
      expect(find.byType(BackButton), findsOneWidget);
    });
  });
}
