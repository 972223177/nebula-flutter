import 'dart:async';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/services/app_init.dart';
import 'package:nebula_flutter/core/services/grpc/app_lifecycle_notifier.dart';
import 'package:nebula_flutter/core/services/grpc/connection_guard_service.dart';
import 'package:nebula_flutter/core/services/llm/llm_providers.dart';
import 'package:nebula_flutter/core/services/llm/model_manager.dart';
import 'package:nebula_flutter/core/theme/app_colors.dart';
import 'package:nebula_flutter/core/theme/app_motion.dart';
import 'package:nebula_flutter/core/theme/app_theme.dart';
import 'package:nebula_flutter/core/utils/nebula_logger.dart';
import 'package:nebula_flutter/core/widgets/aurora_orbit_glyph.dart';
import 'package:nebula_flutter/core/widgets/connection_status_banner.dart'
    show ConnectionStatusPill;
import 'package:nebula_flutter/core/widgets/debug_tool_fab.dart';
import 'package:nebula_flutter/core/widgets/nebula_background.dart';
import 'package:nebula_flutter/core/widgets/operation_loading.dart';
import 'package:nebula_flutter/core/widgets/top_notification.dart';
import 'package:nebula_flutter/features/model_management/providers/model_management_providers.dart'; // ignore: unused_import
import 'package:nebula_flutter/router/app_back_dispatcher.dart';
import 'package:nebula_flutter/router/app_router.dart';
import 'package:nebula_flutter/router/root_back_handler.dart';

/// 跨平台「退出前释放 LLM 引擎」握手通道。
///
/// 各平台在进程**优雅退出**（graceful terminate）前经此通道通知 Dart 释放原生
/// 资源（LLM 引擎持有的 GPU 设备/上下文），避免 llama.cpp 在进程退出静态析构时
/// 因全局资源集未释放而崩溃（Metal 后端命中 `GGML_ASSERT([rsets->data count] == 0)`
/// 触发 SIGABRT，上游 llama.cpp#17869；Vulkan 后端表现为资源泄漏，防御性补齐）。
///
/// 各平台触发路径：
/// - macOS：`AppDelegate.applicationShouldTerminate` 返回 `.terminateLater` 后调用（保证 await）。
/// - Linux/Windows：Dart 侧 [AppLifecycleListener.onExitRequested]（点击关闭按钮，保证 await）。
/// - iOS/Android：原生生命周期钩子（best-effort，无法保证 Dart dispose 在 terminate 前完成）。
///
/// 仅当 [ModelManager.didLoadModel] 为真（仍有存活引擎）才 dispose；dispose 后由
/// ModelManager 内部翻转该标志，防止重复 dispose 导致进程悬挂。
const lifecycleChannel = MethodChannel('nebula/lifecycle');

/// 进程退出前释放已加载的 LLM 引擎（防 llama.cpp GPU 后端退出静态析构崩溃）。
///
/// 供 macOS 原生握手（MethodChannel）与 Linux/Windows 的 [AppLifecycleListener]
/// 共用。仅当仍有存活引擎时 dispose；清理失败绝不让异常上抛阻塞退出。
Future<void> disposeLlmEnginesIfNeeded() async {
  if (!ModelManager.didLoadModel) return;
  try {
    final manager = container!.read(modelManagerProvider);
    await manager.forceUnload();
  } catch (e) {
    // 清理失败绝不可阻塞进程退出；资源集是否已在存活期释放决定静态析构是否断言。
    debugPrint('退出前 LLM 引擎清理失败（忽略）: $e');
  }
}

Future<void> handleLifecycleMethodCall(MethodCall call) async {
  if (call.method == 'requestTerminateCleanup') {
    await disposeLlmEnginesIfNeeded();
  }
}

/// Linux/Windows 桌面端点击关闭按钮时触发（Flutter `requestAppExit`）。
/// await 释放引擎后再允许退出，确保存活期内完成 dispose。
Future<AppExitResponse> onExitRequested() async {
  await disposeLlmEnginesIfNeeded();
  return AppExitResponse.exit;
}

/// 全局容器引用，供退出清理读取 ModelManager 释放引擎。
/// 在 [main] 中于 [ProviderContainer] 创建后立即赋值。
ProviderContainer? container;

/// 应用根 Widget。
///
/// 启动流程：闪屏 → AppInit → DevHost 弹窗 → GoRouter 主页。
/// 单层 [MaterialApp.router]，不再嵌套。
class NebulaApp extends ConsumerStatefulWidget {
  const NebulaApp({super.key});

  @override
  ConsumerState<NebulaApp> createState() => NebulaAppState();
}

/// [NebulaApp] 的启动状态管理。
///
/// 负责三路分支：启动页（splash）→ 启动失败（error）→ 正常应用（router）。
/// 不公开构造；通过 [NebulaApp.createState] 实例化。
class NebulaAppState extends ConsumerState<NebulaApp> {
  static final _log = const NebulaLogger('Bootstrap');

  Object? _error;

  /// 系统返回键处理器：遮罩激活时按返回键先关闭遮罩。
  late final LoadingBarrierBackDispatcher _backDispatcher;

  @override
  void initState() {
    super.initState();
    _backDispatcher = LoadingBarrierBackDispatcher(
      container: ProviderScope.containerOf(context, listen: false),
    );
    Future.microtask(_bootstrap);
  }

  Future<void> _bootstrap() async {
    try {
      final container = ProviderScope.containerOf(context, listen: false);
      TopNotification.init(container);
      await AppInit.run(container);

      // 注册生命周期观察者 + 启动前台恢复守卫
      ref.read(appLifecycleNotifierProvider);
      ref.read(connectionGuardProvider);

      // 非 Release 模式：连接失败时引导用户点击悬浮按钮修改 IP
      if (!kReleaseMode && !AppInit.isGrpcReady) {
        TopNotification.showError('连接失败，点击边缘悬浮按钮修改服务器地址');
      }

      if (mounted) setState(() {});
    } catch (e, st) {
      _log.error('启动失败', error: e, stackTrace: st);
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    // 启动失败
    if (_error != null) return _buildErrorPage();

    // 闪屏 / DevHost 弹窗阶段
    if (!AppInit.isReady) return _buildSplashPage();

    // 真正的应用
    final router = ref.watch(goRouterProvider);
    return MaterialApp.router(
      title: 'Nebula Chat',
      debugShowCheckedModeBanner: false,
      // 不使用 routerConfig：Flutter 断言规定 routerConfig 与 backButtonDispatcher
      // 互斥（提供 routerConfig 时禁止再提供其他 router 委托）。此处显式展开 GoRouter
      // 的三个委托 + 自定义 RootBackButtonDispatcher，保留 LoadingBarrierBackDispatcher
      // 在根页面拦截系统返回键、先关闭 loading 遮罩的能力，行为与原 routerConfig 等价。
      routeInformationProvider: router.routeInformationProvider,
      routeInformationParser: router.routeInformationParser,
      routerDelegate: router.routerDelegate,
      backButtonDispatcher: _backDispatcher,
      // 强制 Flutter 接管所有系统返回（predictive back）。GoRouter 的嵌套
      // Navigator 在 Android 13+ predictive back 下，根 shell 路由（isFirst +
      // bubble）会向系统误报 `canHandlePop: false`，与抽屉/子页/弹窗的 `true`
      // 在 RouteNotificationMessages 聚合时被覆盖 → 系统直接 finish Activity。
      // 本项目所有返回本就应由 Flutter 接管（抽屉/弹窗先关，根路由交 PopScope /
      // BackButtonDispatcher 做二次退出，真正退出走显式 SystemNavigator.pop），
      // 故恒置 true，确保框架始终处理返回。详见 docs/_meta/ 之外的返回改造说明。
      onNavigationNotification: forceFrameworkHandlesBack,
      // 由 (亮度, 调色板) 构建：themeMode 控制明暗，paletteProvider 控制品牌
      // 色族；二者任一变化均触发重建，默认调色板下与既有 light/dark 像素等价。
      theme: AppTheme.fromPalette(Brightness.light, ref.watch(paletteProvider)),
      darkTheme: AppTheme.fromPalette(Brightness.dark, ref.watch(paletteProvider)),
      themeMode: ref.watch(themeProvider),
      // 主题切换 250ms crossfade（plan 微交互清单）：浅/暗切换时颜色
      // 与 surface 层级平滑过渡，避免硬切。曲线走 AppMotion.standard。
      themeAnimationDuration: AppMotion.medium,
      themeAnimationCurve: AppMotion.standard,
      builder: (context, child) {
        // 暗色极光主场（commit ui-dark-aurora）：让所有页面浮在
        // NebulaBackground（Stack[AuroraGradient + 双 halo + child]）之上，
        // 与启动期 5 端底色 / Android SplashScreen（commit 3906751 / 433c78b）
        // 视觉一致。light 模式走 stock `scheme.surface` 平涂。
        //
        // 仅包裹 child：DebugToolFab 与 LoadingBarrier 仍叠在最上层，
        // 不受背景影响（fab 是浮动调试入口、barrier 是全屏遮罩）。
        final isDark = Theme.of(context).brightness == Brightness.dark;
        return Stack(
          children: [
            if (isDark) NebulaBackground(child: child!) else child!,
            const ConnectionStatusPill(), // Phase 27: 持久连接状态方块（右上角极光药丸）
            if (!kReleaseMode) const DebugToolFab(),
            const LoadingBarrier(),
          ],
        );
      },
    );
  }

  Widget _buildSplashPage() {
    // 启动页是视觉锚点，**不跟随调色板 / 系统亮度**切换：
    //   · 底色固定为中性墨底 [AppColors.background]——所有 [AppPalette] 的
    //     `background` 共享该值，且与 Android `launch_background_color` /
    //     iOS `LaunchScreen.storyboard` 同源，保证「系统 splash → Flutter
    //     splash → 主界面」无颜色跳变（换肤也不会跳，因为换的是品牌色不是底）；
    //   · 避开 FlutterActivity 第一帧前 `MediaQuery.platformBrightnessOf`
    //     未稳定导致的亮色 surface 渗漏（曾表现为 splash 显示白底）。
    // 品牌 glyph 仍用固定品牌色（seed / aurora），文字与加载指示取 onDeep
    // （白色）与极光青绿强调，与底色高对比。
    return const Directionality(
      textDirection: TextDirection.ltr,
      child: Material(
        color: AppColors.background,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // 双极光轨品牌 glyph — 与 AppIcon / Adaptive Icon 同源。
              AuroraOrbitGlyph(
                size: 72,
                indigo: AppColors.seed,
                aurora: AppColors.aurora,
              ),
              SizedBox(height: 24),
              Text(
                'Nebula',
                style: TextStyle(
                  color: AppColors.onDeep,
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                ),
              ),
              SizedBox(height: 32),
              SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  valueColor: AlwaysStoppedAnimation<Color>(AppColors.aurora),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildErrorPage() => Directionality(
    textDirection: TextDirection.ltr,
    // 启动失败页背景与 splash / 主界面一致（[AppColors.background] 中性墨底），
    // 避免「系统 splash → Flutter splash → 启动失败页 → 主界面」之间出现色差
    // （历史上启动失败页曾用 AppColors.seed，与相邻页明显跳变）。
    child: Material(
      color: AppColors.background,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, color: AppColors.onDeep, size: 48),
            const SizedBox(height: 16),
            const Text(
              '启动失败',
              style: TextStyle(color: AppColors.onDeep, fontSize: 18),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () {
                setState(() => _error = null);
                Future.microtask(_bootstrap);
              },
              child: const Text(
                '重试',
                style: TextStyle(color: AppColors.onDeepMuted),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
