/// Skill Manifest 签名公钥（Ed25519）。
///
/// 用途：客户端验签远程下发的 Skill Manifest（external/skills/list|get），
/// 防止中间人篡改 enabled/min_client_version 等加载开关。
/// 服务端用配对的私钥签名（环境变量 SKILL_MANIFEST_PRIVATE_KEY），客户端用本公钥验签。
///
/// 公钥可公开内置（非对称，泄露不影响安全）；轮换时更新本文件 + 递增 keyId。
///
/// 对应后端 `com.nebula.common.crypto.SkillManifestSigner`，keyId="v1"。
/// 签名覆盖 `id+version+enabled+min_client_version+manifest_json` 规范化序列
/// （`字段名=值` 以 `|` 分隔，顺序固定），验签时须按同序列重建。
class ManifestPublicKey {
  /// 当前生效的 key_id（服务端签名时携带，客户端据此选公钥验签）。
  static const String keyId = 'v1';

  /// Ed25519 公钥，PEM 格式（X.509 SubjectPublicKeyInfo）。
  static const String pem = '''
-----BEGIN PUBLIC KEY-----
MCowBQYDK2VwAyEA6+GsFjUHZnC4NJpJ4vpEaMWQAH1UjPHDF6a2VZNu7yM=
-----END PUBLIC KEY-----
''';

  /// 公钥 base64（DER，SPKI），供程序化解析用（如用 dart:convert 直接解码）。
  ///
  /// 与 [pem] 同源（X.509 SubjectPublicKeyInfo 的 DER 字节 base64 编码）。
  static const String base64 = 'MCowBQYDK2VwAyEA6+GsFjUHZnC4NJpJ4vpEaMWQAH1UjPHDF6a2VZNu7yM=';
}
