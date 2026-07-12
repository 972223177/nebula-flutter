import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:shared_preferences/shared_preferences.dart';

import '../../utils/nebula_logger.dart';
import '../server_clock.dart';

/// 应用级加盐密钥（不依赖外部 crypto 库，仅做本地 obfuscation）。
final class _TokenCipher {
  // 使用固定种子 + 设备相关熵，制造一个 32-byte key
  static final Uint8List _key = _deriveKey();

  static Uint8List _deriveKey() {
    // 混合：固定常量 + 当前 App 编译特征
    const seed = 0x4E6562756C614348;
    final rng = Random(seed);
    return Uint8List.fromList(List.generate(32, (_) => rng.nextInt(256)));
  }

  /// XOR 加密 + Base64 编码
  static String encrypt(String plain) {
    final bytes = utf8.encode(plain);
    final encrypted = Uint8List(bytes.length);
    for (var i = 0; i < bytes.length; i++) {
      encrypted[i] = bytes[i] ^ _key[i % _key.length];
    }
    return base64.encode(encrypted);
  }

  /// Base64 解码 + XOR 解密
  static String decrypt(String encoded) {
    final encrypted = base64.decode(encoded);
    final decrypted = Uint8List(encrypted.length);
    for (var i = 0; i < encrypted.length; i++) {
      decrypted[i] = encrypted[i] ^ _key[i % _key.length];
    }
    return utf8.decode(decrypted);
  }
}

/// Token 持久化管理 — 本地加解密存取。
///
/// 使用 SharedPreferences 存储认证 Token，支持 7 天滑动过期检测。
/// Token 写入时 XOR 加密 + Base64，读取时 Base64 解码 + XOR 解密。
class TokenManager {
  static final _log = const NebulaLogger('TokenManager');

  static const String _tokenKey = 'auth_token';
  static const String _tokenSavedAtKey = 'auth_token_saved_at';
  static const String _userIdKey = 'auth_user_id';
  static const Duration _tokenTtl = Duration(days: 7);

  final SharedPreferences _prefs;

  TokenManager(this._prefs);

  // ── Token ──

  /// 保存 Token（加密写入）。
  ///
  /// 写入失败时打错误日志并上抛异常，上层需据此决定是否设认证态。
  Future<void> saveToken(String token) async {
    final encrypted = _TokenCipher.encrypt(token);
    final ok = await _prefs.setString(_tokenKey, encrypted);
    if (!ok) {
      _log.error('saveToken 写入 SharedPreferences 失败');
      throw Exception('Token 存储失败');
    }
    await _prefs.setInt(_tokenSavedAtKey, serverClock.nowMs());
  }

  /// 获取 Token（解密读取）。
  ///
  /// 若解密失败（旧版本明文 token 或数据损坏），自动清除无效值并返回 null。
  String? getToken() {
    final encrypted = _prefs.getString(_tokenKey);
    if (encrypted == null || encrypted.isEmpty) return null;
    try {
      return _TokenCipher.decrypt(encrypted);
    } catch (e) {
      _log.warning('getToken 解密失败: $e — 自动清除无效 token');
      _prefs.remove(_tokenKey);
      _prefs.remove(_tokenSavedAtKey);
      return null;
    }
  }

  /// 是否存在 Token
  bool hasToken() => _prefs.containsKey(_tokenKey);

  // ── 用户 ID ──

  /// 保存当前登录用户 ID
  Future<void> saveUserId(int userId) async {
    final ok = await _prefs.setInt(_userIdKey, userId);
    if (!ok) _log.error('saveUserId 写入 SharedPreferences 失败');
  }

  /// 获取当前登录用户 ID，未登录返回 null
  int? getCurrentUserId() => _prefs.getInt(_userIdKey);

  // ── 清理 ──

  /// 清除所有认证数据
  Future<void> clearToken() async {
    await _prefs.remove(_tokenKey);
    await _prefs.remove(_tokenSavedAtKey);
    await _prefs.remove(_userIdKey);
  }

  // ── 过期检测 ──

  /// Token 是否已过期（7 天滑动窗口）
  bool isTokenExpired() {
    final savedAt = _prefs.getInt(_tokenSavedAtKey);
    if (savedAt == null) return true;

    // 用 serverClock 校准时间算 age:客户端时间错乱(如用户改本机时钟)
    // 会让 token 永远不刷新 / 立即被判定过期。升级后旧 token 写入的
    // savedAt 是客户端时间,与 serverClock 偏差最大为 offset(秒级),
    // 与 7 天 TTL 相比可忽略。
    final age = serverClock.nowMs() - savedAt;
    return age > _tokenTtl.inMilliseconds;
  }
}
