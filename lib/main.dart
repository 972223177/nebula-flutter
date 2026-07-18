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
import 'core/widgets/nebula_background.dart';
import 'core/widgets/operation_loading.dart';
import 'core/widgets/top_notification.dart';
import 'features/model_management/providers/model_management_providers.dart'; // ignore: unused_import
import 'router/app_back_dispatcher.dart';
import 'router/app_router.dart';
import 'router/root_back_handler.dart';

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
            // 仅非 Release 模式显示调试工具悬浮按钮
            if (!kReleaseMode) const DebugToolFab(),
            const LoadingBarrier(),
          ],
        );
      },
    );
  }

  Widget _buildSplashPage() {
    // 启动页是品牌视觉锚点，不跟随系统亮度切换：
    //   · 底色固定为 `AppColors.seedDeep`，与 Android 系统 splash
    //     (LaunchTheme.windowSplashScreenBackground = #1A1545) 同源，
    //     保证「系统 splash -> Flutter splash」过渡无视觉跳变；
    //   · 避开 FlutterActivity 第一帧前 `MediaQuery.platformBrightnessOf`
    //     未稳定导致的亮色 surface 渗漏（曾表现为 splash 显示白底）。
    // 文字与加载指示固定取 onDeep（白色）与极光青绿强调，与底色高对比。
    return const Directionality(
      textDirection: TextDirection.ltr,
      child: Material(
        color: AppColors.seedDeep,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // 双极光轨品牌 glyph — 与 AppIcon / Adaptive Icon 同源。
              _AuroraOrbitGlyph(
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
    // 启动失败页背景与 splash / 主 app 一致（AppColors.seedDeep），
    // 避免「系统 splash（seedDeep） → Flutter splash（seedDeep） →
    // 启动失败页（原本 AppColors.seed）→ 主 app（seedDeep）」之间的
    // 颜色跳变。三处全部 seedDeep（commit 3906751 / 433c78b 已为
    // splash / 启动页 glyph 打下基础，本 PR 收口启动失败页 + 主 app）。
    child: Material(
      color: AppColors.seedDeep,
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

/// 启动页品牌 glyph —「双极光轨」与 AppIcon 同源的极简重绘。
///
/// 视觉构图复用 `assets/icons/source/nebula_icon.svg` 的几何比例（rx/ry/stroke/
/// rotation），通过 [CustomPaint] 在 Dart 侧实时绘制，避免热启动时依赖额外素材或
/// 图片资源。颜色来自 [AppColors.seed] / [AppColors.aurora]，业务下游禁止硬编码
/// 这两个常量（详见 `docs/material3-design.md` 暗色极光令牌层）。
///
/// 适用于仅在 Dart 启动短暂窗口显示的场景（启动页）；完整 AppIcon / Adaptive Icon
/// 由 `tools/generate_app_icon.py` 从 SVG 主稿生成。
class _AuroraOrbitGlyph extends StatelessWidget {
  const _AuroraOrbitGlyph({
    required this.size,
    required this.indigo,
    required this.aurora,
  });

  /// glyph 边长（dp）。
  final double size;

  /// 靛蓝紫（取自 [AppColors.seed]）。
  final Color indigo;

  /// 极光青绿（取自 [AppColors.aurora]）。
  final Color aurora;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _AuroraOrbitPainter(indigo: indigo, aurora: aurora),
        ),
      ),
    );
  }
}

class _AuroraOrbitPainter extends CustomPainter {
  _AuroraOrbitPainter({required this.indigo, required this.aurora});

  final Color indigo;
  final Color aurora;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final cx = w / 2;
    final cy = w / 2;

    // 与 nebula_icon.svg 主稿保持比例一致的几何参数：
    // rx/ry/stroke 取 SVG 在 1024 画布上的归一化值，便于任意 size 复用。
    final rx = w * 0.3225;
    final ry = w * 0.1465;
    final stroke = w * 0.0762;
    final bloomR = w * 0.166;
    final coreR = w * 0.0156;
    final innerGlowR = w * 0.0352;

    // 中心 halo（极光青绿柔光），用来铺氛围。
    final haloPaint = Paint()
      ..shader = RadialGradient(
        colors: <Color>[
          aurora.withValues(alpha: 0.28),
          aurora.withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromCircle(center: Offset(cx, cy), radius: w / 2));
    canvas.drawCircle(Offset(cx, cy), w / 2, haloPaint);

    void drawOrbit(double angleDeg, Color baseColor, Color highlight) {
      canvas.save();
      canvas.translate(cx, cy);
      canvas.rotate(angleDeg * 3.14159265 / 180);
      final rect = Rect.fromCenter(
        center: Offset.zero,
        width: rx * 2,
        height: ry * 2,
      );
      final ringPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[highlight, baseColor],
        ).createShader(rect);
      canvas.drawOval(rect, ringPaint);
      canvas.restore();
    }

    // 靛蓝紫轨道（-26°）。
    drawOrbit(-26, indigo, Color.lerp(indigo, Colors.white, 0.45) ?? indigo);
    // 极光青绿轨道（+26°）。
    drawOrbit(26, aurora, Color.lerp(aurora, Colors.white, 0.55) ?? aurora);

    // 中心 bloom（多层径向）。
    final bloomPaint = Paint()
      ..shader = RadialGradient(
        colors: <Color>[
          Colors.white,
          aurora.withValues(alpha: 0.85),
          aurora.withValues(alpha: 0.45),
          aurora.withValues(alpha: 0.0),
        ],
        stops: const <double>[0.0, 0.22, 0.55, 1.0],
      ).createShader(Rect.fromCircle(center: Offset(cx, cy), radius: bloomR));
    canvas.drawCircle(Offset(cx, cy), bloomR, bloomPaint);

    // 内部青绿晕 + 白色高光核心。
    canvas.drawCircle(
      Offset(cx, cy),
      innerGlowR,
      Paint()..color = aurora.withValues(alpha: 0.55),
    );
    canvas.drawCircle(Offset(cx, cy), coreR, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(covariant _AuroraOrbitPainter old) =>
      old.indigo != indigo || old.aurora != aurora;
}
