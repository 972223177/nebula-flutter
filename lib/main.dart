import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/app_shell.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  final c = ProviderContainer();
  container = c;
  lifecycleChannel.setMethodCallHandler(handleLifecycleMethodCall);
  AppLifecycleListener(onExitRequested: onExitRequested);

  runApp(
    UncontrolledProviderScope(container: c, child: const NebulaApp()),
  );
}
