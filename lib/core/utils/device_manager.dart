import 'dart:io' show Platform;

import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import 'package:nebula_flutter/generated/nebula/common/common.pbenum.dart';

/// 设备标识管理。
///
/// 生成并持久化 device_id，根据 Platform 返回设备类型。
class DeviceManager {
  static const String _deviceIdKey = 'device_id';
  static const Uuid _uuid = Uuid();

  final SharedPreferences _prefs;

  DeviceManager(this._prefs);

  /// 获取设备 ID：首次运行生成 UUID v4，后续返回持久化值
  String getDeviceId() {
    final existing = _prefs.getString(_deviceIdKey);
    if (existing != null) return existing;

    final newId = _uuid.v4();
    _prefs.setString(_deviceIdKey, newId);
    return newId;
  }

  /// 根据平台获取设备类型
  DeviceType getDeviceType() {
    if (Platform.isAndroid) return DeviceType.MOBILE;
    if (Platform.isIOS) return DeviceType.MOBILE;
    if (Platform.isMacOS) return DeviceType.DESKTOP;
    if (Platform.isLinux) return DeviceType.DESKTOP;
    if (Platform.isWindows) return DeviceType.DESKTOP;
    throw UnimplementedError('Unsupported platform');
  }
}
