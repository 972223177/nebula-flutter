import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/app/app_shell.dart';

/// 必须持有引用防止 GC 回收，否则 [AppLifecycleListener.onExitRequested]
/// 在 Linux/Windows 退出前不被调用，llama.cpp 静态析构崩溃无法预防。
// ignore: unused_element — 只赋值不读取，用于阻止 GC 回收 listener。
AppLifecycleListener? _exitListener;

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  final c = ProviderContainer();
  container = c;
  lifecycleChannel.setMethodCallHandler(handleLifecycleMethodCall);
  _exitListener = AppLifecycleListener(onExitRequested: onExitRequested);

  runApp(
    UncontrolledProviderScope(container: c, child: const NebulaApp()),
  );
}
