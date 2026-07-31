import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:shared_preferences/shared_preferences.dart';

import 'package:nebula_flutter/core/utils/nebula_logger.dart';
import 'package:nebula_flutter/core/services/server_clock.dart';

/// 应用级本地混淆器（不依赖外部 crypto 库）。
///
/// 职责：在 token 落盘到 SharedPreferences 之前做一层 XOR + Base64，
/// 避免 token 以明文躺在本地存储里。注意这**不是真正的加密**，仅做本地
/// obfuscation（混淆），详见文末「安全警示」。
///
/// ── 各成员说明 ──
/// * `_deriveKey()`：用固定 seed 的确定性伪随机数生成器 [Random] 造一把
///   32 字节密钥。给定同一 seed，每次运行生成的数字序列完全一致，因此任何
///   一次启动算出的 key 都相同——这是对称加解密的前提（加密/解密用同一把 key）。
///   seed `0x4E6562756C614348` 即 `'NebulaCH'` 的 ASCII 拼成的整数，纯当固定盐。
/// * `encrypt()`：先 `utf8.encode` 把字符串变成 UTF-8 字节，再逐字节与 key
///   做 XOR（`^`，同或归零、异或还原，故加解密是同一运算），key 不足时按
///   `i % key.length` 循环复用；最后 `base64.encode` 把二进制字节编码成可打印
///   字符串，因为 SharedPreferences 只能 `setString` 存文本。
/// * `decrypt()`：逆过程——`base64.decode` 回字节，再 XOR 一次 key，
///   `utf8.decode` 还原字符串。
///
/// ── 用到的 Dart 标准库工具 ──
/// * `dart:convert` 的 [utf8]：String ⇄ `List<int>`（UTF-8 字节）。XOR 只能对字节
///   运算，故加密前编成字节、解密后再解码回字符串。
/// * `dart:convert` 的 [base64]：字节 ⇄ 可打印 ASCII 字符串。加密结果是二进制，
///   必须 Base64 成文本才能存入 SharedPreferences。
/// * `dart:math` 的 [Random]：配合固定 seed 稳定生成同一把 32 字节 key。
/// * `dart:typed_data` 的 [Uint8List]：固定长度无符号 8 位整数数组，高效表示
///   字节序列，XOR 逐字节操作在其上进行。
///
/// ── 安全警示 ──
/// 这把 key 是**常量、写死在 app 二进制里**，对全世界所有安装包都一样。攻击者
/// 反编译即可拿到 key，再 XOR 一遍就能解出所有本地 token——只防「用文件管理器
/// 直接看到明文 token」，不防「有心逆向的人」。此外 XOR + Base64 有个容错好处：
/// 数据损坏或遇到旧版明文 token 时，`base64.decode`/`utf8.decode` 会抛异常，
/// 上层 `getToken()` 的 try/catch 会自动清掉坏值返回 null。
///
/// 建议替换：若需要真正的本地安全存储，应使用 `flutter_secure_storage`
/// （走系统钥匙串 / Keystore，密钥不进应用二进制、不可被反编译提取），而非
/// 当前这种写死 key 的混淆方案。当前仅作为会话 token 的轻量保护仍可接受
/// （token 自带 7 天过期 + 服务端可随时吊销）。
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
/// 【单一操作入口】TokenManager 是本应用对认证 Token（及登录用户 ID）**唯一**
/// 的读写入口与事实源（SSOT）。任何代码都**必须**经由此类存取 token，禁止
/// 直接读取 SharedPreferences 的 `auth_token` 等底层 key，也不允许在别处缓存
/// 一份裸 token：
/// - 写：统一走 [saveToken] / [saveUserId]，写入时由 [_TokenCipher] 加密；
/// - 读：统一走 [getToken] / [getCurrentUserId]，读取时解密并容错坏值；
/// - 清：统一走 [clearToken]，三件套 key 一并清理。
/// 这样加解密、7 天滑动过期检测（[isTokenExpired]）、坏值自愈等逻辑只此一处，
/// 避免散落多处导致不一致或被绕过。
///
/// 存储后端为 SharedPreferences，支持 7 天滑动过期检测。
/// Token 写入时 XOR 加密 + Base64，读取时 Base64 解码 + XOR 解密（详见 [_TokenCipher]）。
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

  /// 是否存在可用的 Token。
  ///
  /// 委托 [getToken] 判断：不仅检查 key 存在，还会过滤空值/解密失败的坏值
  /// （[getToken] 失败时会自动清除无效 key 并返回 null），因此比单纯的
  /// [SharedPreferences.containsKey] 更权威——只有能成功解出的有效 token
  /// 才返回 true。
  ///
  /// 性能提示：本方法每次都会走 [getToken] 的完整解密链路（base64 解码 +
  /// XOR 异或 + UTF-8 解码，复杂度 O(n)，n 为 token 长度），[SharedPreferences]
  /// 本身为内存读、无磁盘 I/O，绝对开销在微秒级。但相较纯 [SharedPreferences.containsKey]
  /// 的 O(1) 内存哈希查表，它确实多了一份解码工作，**不可在渲染热循环 / 高频
  /// 回调里频繁调用**，应仅用于启动鉴权、登录态判定等低频节点；若需反复判断，
  /// 请在上层缓存结果而非重复调用。
  bool hasToken() => getToken() != null;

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
