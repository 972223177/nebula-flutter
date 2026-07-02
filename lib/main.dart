import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/services/app_init.dart';
import 'core/services/grpc/app_lifecycle_notifier.dart';
import 'core/services/grpc/connection_guard_service.dart';
import 'core/services/local/database.dart';
import 'core/services/local/database_provider.dart';
import 'core/theme/app_theme.dart';
import 'core/utils/nebula_logger.dart';
import 'core/widgets/top_notification.dart';
import 'router/app_router.dart';

/// Nebula 品牌色（与 AppTheme._seedColor 一致）
const _brandColor = Color(0xFF4A90D9);

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  final db = AppDatabase();
  final container = ProviderContainer(
    overrides: [appDatabaseProvider.overrideWithValue(db)],
  );

  runApp(
    UncontrolledProviderScope(
      container: container,
      child: const NebulaApp(),
    ),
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
  static final _log = NebulaLogger('Bootstrap');

  Object? _error;
  bool _showingDialog = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(_bootstrap);
  }

  Future<void> _bootstrap() async {
    try {
      final container = ProviderScope.containerOf(context, listen: false);
      await AppInit.run(container);

      // 注册生命周期观察者 + 启动前台恢复守卫
      ref.read(appLifecycleNotifierProvider);
      ref.read(connectionGuardProvider);

      if (!kReleaseMode && AppInit.needsDevHostConfig) {
        await _showDevHostDialog();
      }

      if (mounted) setState(() {});
    } catch (e, st) {
      _log.error('启动失败', error: e, stackTrace: st);
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _showDevHostDialog() async {
    if (_showingDialog) return;
    _showingDialog = true;

    final host = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const _DevHostInputDialog(),
    );

    if (host == null || host.trim().isEmpty) {
      _showingDialog = false;
      return;
    }

    final ok = await AppInit.retryWithHost(host.trim());
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('连接 $host 失败，请检查 IP 是否正确')),
      );
    }
    _showingDialog = false;
  }

  @override
  Widget build(BuildContext context) {
    // 启动失败
    if (_error != null) return _buildErrorPage();

    // 闪屏 / DevHost 弹窗阶段
    if (!AppInit.isReady) return _buildSplashPage();

    // 启动完成 → 初始化 TopNotification（需要有效 context）
    TopNotification.init(ProviderScope.containerOf(context));

    // 真正的应用
    final router = ref.watch(goRouterProvider);
    return MaterialApp.router(
      title: 'Nebula Chat',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: ref.watch(themeProvider),
      routerConfig: router,
    );
  }

  Widget _buildSplashPage() => Directionality(
        textDirection: TextDirection.ltr,
        child: Material(
          color: _brandColor,
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: const [
                Icon(Icons.chat_bubble_outline, color: Colors.white, size: 64),
                SizedBox(height: 24),
                Text('Nebula Chat',
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 24,
                        fontWeight: FontWeight.bold)),
                SizedBox(height: 32),
                SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    valueColor: AlwaysStoppedAnimation<Color>(Colors.white70),
                  ),
                ),
              ],
            ),
          ),
        ),
      );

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
                const Text('启动失败',
                    style: TextStyle(color: Colors.white, fontSize: 18)),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: () {
                    setState(() => _error = null);
                    Future.microtask(_bootstrap);
                  },
                  child: const Text('重试',
                      style: TextStyle(color: Colors.white70)),
                ),
              ],
            ),
          ),
        ),
      );
}

/// 开发机 IP 输入对话框。
class _DevHostInputDialog extends StatefulWidget {
  const _DevHostInputDialog();

  @override
  State<_DevHostInputDialog> createState() => _DevHostInputDialogState();
}

class _DevHostInputDialogState extends State<_DevHostInputDialog> {
  final _controller = TextEditingController(text: "192.168.31.197");
  final _formKey = GlobalKey<FormState>();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('配置开发机地址'),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('检测到真机调试，请输入开发机局域网 IP：',
                style: TextStyle(fontSize: 14)),
            const SizedBox(height: 12),
            TextFormField(
              controller: _controller,
              autofocus: true,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                hintText: '例如 192.168.31.197',
                prefixIcon: Icon(Icons.computer),
                border: OutlineInputBorder(),
              ),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? '请输入 IP 地址' : null,
              onFieldSubmitted: (_) => _submit(),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('跳过'),
        ),
        FilledButton(
          onPressed: _submit,
          style: FilledButton.styleFrom(
            minimumSize: const Size(64, 40),
            padding: const EdgeInsets.symmetric(horizontal: 16),
          ),
          child: const Text('连接'),
        ),
      ],
    );
  }

  void _submit() {
    if (_formKey.currentState?.validate() ?? false) {
      Navigator.of(context).pop(_controller.text.trim());
    }
  }
}
