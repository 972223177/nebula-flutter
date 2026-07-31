import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:nebula_flutter/core/services/app_init.dart';
import 'package:nebula_flutter/core/utils/device_manager.dart';

/// SharedPreferences Provider
final sharedPreferencesProvider = Provider<SharedPreferences>((ref) {
  return AppInit.sharedPreferences;
});

/// DeviceManager Provider
final deviceManagerProvider = Provider<DeviceManager>((ref) {
  final prefs = ref.watch(sharedPreferencesProvider);
  return DeviceManager(prefs);
});
