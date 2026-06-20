import 'package:shared_preferences/shared_preferences.dart';

/// Token 持久化管理。
///
/// 使用 SharedPreferences 存储认证 Token，支持 7 天滑动过期检测。
class TokenManager {
  static const String _tokenKey = 'auth_token';
  static const String _tokenSavedAtKey = 'auth_token_saved_at';
  static const String _userIdKey = 'auth_user_id';
  static const Duration _tokenTtl = Duration(days: 7);

  final SharedPreferences _prefs;

  TokenManager(this._prefs);

  /// 保存 Token 及当前时间戳
  Future<void> saveToken(String token) async {
    await _prefs.setString(_tokenKey, token);
    await _prefs.setInt(_tokenSavedAtKey, DateTime.now().millisecondsSinceEpoch);
  }

  /// 获取 Token
  String? getToken() {
    return _prefs.getString(_tokenKey);
  }

  /// 是否存在 Token
  bool hasToken() {
    return _prefs.containsKey(_tokenKey);
  }

  /// 保存当前登录用户 ID（login / tokenReconnect / register 成功后调用）。
  Future<void> saveUserId(int userId) async {
    await _prefs.setInt(_userIdKey, userId);
  }

  /// 获取当前登录用户 ID，未登录返回 null。
  int? getCurrentUserId() {
    return _prefs.getInt(_userIdKey);
  }

  /// 清除 Token
  Future<void> clearToken() async {
    await _prefs.remove(_tokenKey);
    await _prefs.remove(_tokenSavedAtKey);
    await _prefs.remove(_userIdKey);
  }

  /// Token 是否已过期（7 天滑动窗口）
  bool isTokenExpired() {
    final savedAt = _prefs.getInt(_tokenSavedAtKey);
    if (savedAt == null) return true;

    final age = DateTime.now().millisecondsSinceEpoch - savedAt;
    return age > _tokenTtl.inMilliseconds;
  }
}
