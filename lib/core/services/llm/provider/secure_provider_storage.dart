/// Provider API Key 平台级安全存储（D-08 安全红线落地）。
///
/// 基于 `flutter_secure_storage`（v10.3.1）实现 API Key 的 Keystore / Keychain
/// 加密存储。key 命名 `'provider_$providerId'`。
///
/// 安全约定：
/// - API Key **不入**全局 Riverpod Provider（避免跨组件意外持有）。
/// - **不日志**、不打印明文（禁止在 catch 里 print config.apiKey）。
/// - 采用 v10 默认 `AndroidOptions()`（AES-GCM + RSA OAEP，Keystore 加密），
///   不启用已废弃的 `encryptedSharedPreferences`（v11 将移除，忽略该参数）。
/// - [PlatformException] 容错：读取失败返回 null（降级为未配置态）。
///
/// 依赖注入：默认用 [FlutterSecureStorage]（真实 Keychain/Keystore）；测试可注入
/// 窄接口 [SecureKeyValueStore] 的内存 Fake，避免耦合包内复杂接口。
library;

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// 极简安全 Key-Value 存储接口（可注入，便于测试）。
///
/// 仅暴露写 / 读 / 删三个操作。默认实现 [SecureProviderStorage] 用
/// `flutter_secure_storage`；测试注入内存 Fake。
abstract interface class SecureKeyValueStore {
  Future<void> write(String key, String value);
  Future<String?> read(String key);
  Future<void> delete(String key);
}

/// 基于 [FlutterSecureStorage] 的默认安全存储实现。
final class SecureFlutterStorage implements SecureKeyValueStore {
  final FlutterSecureStorage _storage;

  const SecureFlutterStorage([FlutterSecureStorage? storage])
      : _storage = storage ??
            const FlutterSecureStorage(
              // v10 默认即安全（AES-GCM + RSA OAEP）；显式声明不含 biometrics。
              aOptions: AndroidOptions(),
            );

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

/// Provider API Key 安全存储门面。
final class SecureProviderStorage {
  final SecureKeyValueStore _store;

  const SecureProviderStorage([SecureKeyValueStore? store])
      : _store = store ?? const SecureFlutterStorage();

  /// 存储指定 [providerId] 的 API Key（明文只存在于平台加密容器）。
  Future<void> saveApiKey(String providerId, String apiKey) async {
    await _store.write(_keyFor(providerId), apiKey);
  }

  /// 读取指定 [providerId] 的 API Key；未配置或异常返回 null。
  Future<String?> readApiKey(String providerId) async {
    try {
      return await _store.read(_keyFor(providerId));
    } on PlatformException {
      return null; // 平台读取失败 → 视为未配置，不抛（降级安全）。
    }
  }

  /// 删除指定 [providerId] 的 API Key。
  Future<void> deleteApiKey(String providerId) async {
    await _store.delete(_keyFor(providerId));
  }

  /// 统一 key 命名（`provider_$providerId`）。
  static String _keyFor(String providerId) => 'provider_$providerId';
}
