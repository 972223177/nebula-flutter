import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'device_manager.dart';

/// SharedPreferences Provider
final sharedPreferencesProvider = Provider<SharedPreferences>((ref) {
  throw UnimplementedError('SharedPreferences 需要在 main.dart 中初始化后注入');
});

/// DeviceManager Provider
final deviceManagerProvider = Provider<DeviceManager>((ref) {
  final prefs = ref.watch(sharedPreferencesProvider);
  return DeviceManager(prefs);
});
