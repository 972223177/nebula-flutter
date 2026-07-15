import 'dart:async';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/services/app_init.dart';
import 'core/services/grpc/app_lifecycle_notifier.dart';
import 'core/services/grpc/connection_guard_service.dart';
import 'core/services/llm/llm_providers.dart';
import 'core/services/llm/model_manager.dart';
import 'core/theme/app_colors.dart';
import 'core/theme/app_motion.dart';
import 'core/theme/app_theme.dart';
import 'core/utils/nebula_logger.dart';
import 'core/widgets/debug_tool_fab.dart';
import 'core/widgets/operation_loading.dart';
import 'core/widgets/top_notification.dart';
import 'features/model_management/providers/model_management_providers.dart'; // ignore: unused_import
import 'router/app_back_dispatcher.dart';
import 'router/app_router.dart';

/// Nebula 品牌色（与 [AppColors.seed] 一致）。
const _brandColor = AppColors.seed;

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
const _lifecycleChannel = MethodChannel('nebula/lifecycle');

/// 进程退出前释放已加载的 LLM 引擎（防 llama.cpp GPU 后端退出静态析构崩溃）。
///
/// 供 macOS 原生握手（MethodChannel）与 Linux/Windows 的 [AppLifecycleListener]
/// 共用。仅当仍有存活引擎时 dispose；清理失败绝不让异常上抛阻塞退出。
Future<void> _disposeLlmEnginesIfNeeded() async {
  if (!ModelManager.didLoadModel) return;
  try {
    final manager = _container!.read(modelManagerProvider);
    await manager.forceUnload();
  } catch (e) {
    // 清理失败绝不可阻塞进程退出；资源集是否已在存活期释放决定静态析构是否断言。
    debugPrint('退出前 LLM 引擎清理失败（忽略）: $e');
  }
}

Future<void> _handleLifecycleMethodCall(MethodCall call) async {
  if (call.method == 'requestTerminateCleanup') {
    await _disposeLlmEnginesIfNeeded();
  }
}

/// Linux/Windows 桌面端点击关闭按钮时触发（Flutter `requestAppExit`）。
/// await 释放引擎后再允许退出，确保存活期内完成 dispose。
Future<AppExitResponse> _onExitRequested() async {
  await _disposeLlmEnginesIfNeeded();
  return AppExitResponse.exit;
}

/// 全局容器引用，供退出清理读取 ModelManager 释放引擎。
/// 在 [main] 中于 [ProviderContainer] 创建后立即赋值。
ProviderContainer? _container;

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  final container = ProviderContainer();
  _container = container;
  _lifecycleChannel.setMethodCallHandler(_handleLifecycleMethodCall);
  // Linux/Windows 桌面端优雅退出（点击关闭）走 Dart 侧生命周期回调，
  // 保证 await 释放引擎后再允许进程退出。
  AppLifecycleListener(onExitRequested: _onExitRequested);

  runApp(
    UncontrolledProviderScope(container: container, child: const NebulaApp()),
  );
}

/// 应用根 Widget。
///
/// 启动流程：闪屏 → AppInit → DevHost 弹窗 → GoRouter 主页。
/// 单层 [MaterialApp.router]，不再嵌套。
class NebulaApp extends ConsumerStatefulWidget {
  const NebulaApp({super.key});

  @override
  ConsumerState<NebulaApp> createState() => _NebulaAppState();
}

class _NebulaAppState extends ConsumerState<NebulaApp> {
  static final _log = const NebulaLogger('Bootstrap');

  Object? _error;

  /// 系统返回键处理器：遮罩激活时按返回键先关闭遮罩。
  late final LoadingBarrierBackDispatcher _backDispatcher;

  @override
  void initState() {
    super.initState();
    _backDispatcher = LoadingBarrierBackDispatcher(
      container: ProviderScope.containerOf(context, listen: false),
    )..install();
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
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: ref.watch(themeProvider),
      // 主题切换 250ms crossfade（plan 微交互清单）：浅/暗切换时颜色
      // 与 surface 层级平滑过渡，避免硬切。曲线走 AppMotion.standard。
      themeAnimationDuration: AppMotion.medium,
      themeAnimationCurve: AppMotion.standard,
      builder: (context, child) {
        return Stack(
          children: [
            child!,
            // 仅非 Release 模式显示调试工具悬浮按钮
            if (!kReleaseMode) const DebugToolFab(),
            const LoadingBarrier(),
          ],
        );
      },
    );
  }

  Widget _buildSplashPage() {
    // 跟随系统亮度：直接使用对应主题的背景色（surface），不显示品牌色，
    // 亮/暗模式下均为各自主题的 background 底色。
    final brightness = MediaQuery.platformBrightnessOf(context);
    final scheme = brightness == Brightness.dark
        ? AppTheme.dark.colorScheme
        : AppTheme.light.colorScheme;
    final bgColor = scheme.surface;
    final fgColor = scheme.onSurface;

    return Directionality(
      textDirection: TextDirection.ltr,
      child: Material(
        color: bgColor,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.chat_bubble_outline, color: fgColor, size: 64),
              const SizedBox(height: 24),
              Text(
                'Nebula',
                style: TextStyle(
                  color: fgColor,
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 32),
              SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  valueColor: AlwaysStoppedAnimation<Color>(fgColor),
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
    child: Material(
      color: _brandColor,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, color: Colors.white, size: 48),
            const SizedBox(height: 16),
            const Text(
              '启动失败',
              style: TextStyle(color: Colors.white, fontSize: 18),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () {
                setState(() => _error = null);
                Future.microtask(_bootstrap);
              },
              child: const Text('重试', style: TextStyle(color: Colors.white70)),
            ),
          ],
        ),
      ),
    ),
  );
}

