import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/app/app_shell.dart';
import 'package:nebula_flutter/core/services/auth/auth_port.dart';
import 'package:nebula_flutter/core/services/high_refresh_rate.dart';
import 'package:nebula_flutter/features/auth/providers/auth_port_bridge.dart';

/// 必须持有引用防止 GC 回收，否则 [AppLifecycleListener.onExitRequested]
/// 在 Linux/Windows 退出前不被调用，llama.cpp 静态析构崩溃无法预防。
// ignore: unused_element — 只赋值不读取，用于阻止 GC 回收 listener。
AppLifecycleListener? _exitListener;

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  // 应用侧高刷兜底(Android):ROM 智能刷新策略会把默认显示模式压回 60Hz,
  // 显式请求最高刷新率。fire-and-forget,失败安全(见 high_refresh_rate.dart)。
  unawaited(enableHighRefreshRate());

  final c = ProviderContainer(overrides: [
    // A 类解耦 Step 2：注入认证端口（core 面向接口，feature/auth 实现）。
    authPortProvider.overrideWith((ref) => AuthPortBridge(ref)),
  ]);
  container = c;
  lifecycleChannel.setMethodCallHandler(handleLifecycleMethodCall);
  _exitListener = AppLifecycleListener(onExitRequested: onExitRequested);

  runApp(
    UncontrolledProviderScope(container: c, child: const NebulaApp()),
  );
}
