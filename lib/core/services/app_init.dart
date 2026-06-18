import 'package:shared_preferences/shared_preferences.dart';

import 'auth/token_manager.dart';

/// 延迟初始化的应用服务持有者。
///
/// NebulaBootstrap 完成全部初始化后调用 [init] 设置，
/// Provider 读取时保证已就绪，不再需要嵌套 ProviderScope + overrideWithValue。
class AppInit {
  AppInit._();

  static SharedPreferences? _prefs;
  static TokenManager? _tokenManager;

  /// SharedPreferences 实例（调用前必须已初始化）。
  static SharedPreferences get sharedPreferences {
    assert(_prefs != null, 'AppInit 尚未初始化（SharedPreferences 未就绪）');
    return _prefs!;
  }

  /// TokenManager 实例（调用前必须已初始化）。
  static TokenManager get tokenManager {
    assert(_tokenManager != null, 'AppInit 尚未初始化（TokenManager 未就绪）');
    return _tokenManager!;
  }

  /// 是否已完成初始化。
  static bool get isReady => _prefs != null;

  /// 设置初始化数据。
  ///
  /// 在 [NebulaBootstrap._bootstrap] 中调用，早于任何 Provider 读取。
  static void init({required SharedPreferences prefs}) {
    _prefs = prefs;
    _tokenManager = TokenManager(prefs);
  }
}
