import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/utils/device_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('DeviceManager', () {
    late SharedPreferences prefs;
    late DeviceManager deviceManager;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      deviceManager = DeviceManager(prefs);
    });

    test('getDeviceId 首次返回新值（非空字符串）', () {
      final deviceId = deviceManager.getDeviceId();
      expect(deviceId, isNotEmpty);
    });

    test('getDeviceId 后续调用返回相同值', () {
      final firstId = deviceManager.getDeviceId();
      final secondId = deviceManager.getDeviceId();
      expect(secondId, equals(firstId));
    });

    test('getDeviceId 格式包含连字符（符合 UUID 格式）', () {
      final deviceId = deviceManager.getDeviceId();
      // UUID 应包含连字符
      expect(deviceId.contains('-'), isTrue);
      expect(deviceId.length, greaterThanOrEqualTo(32));
    });

    test('getDeviceId 在 SharedPreferences 中持久化', () {
      final firstId = deviceManager.getDeviceId();
      final savedId = prefs.getString('device_id');
      expect(savedId, equals(firstId));
    });

    test('getDeviceId 跨实例返回相同值', () {
      final firstId = deviceManager.getDeviceId();
      // 新建另一个实例
      final dm2 = DeviceManager(prefs);
      final secondId = dm2.getDeviceId();
      expect(secondId, equals(firstId));
    });
  });
}
