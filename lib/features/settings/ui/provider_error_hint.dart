/// Provider 测试连接/保存错误的「面向用户」提示映射（Phase 8）。
///
/// 原则：**不把原始 Exception 整段甩给用户**——原始详情只经 NebulaLogger 记录到控制台
/// 供排查，界面给可执行的引导提示。避免 `DioException` 的 `validateStatus` 技术
/// 性 dump、或 `PlatformException(-34018)` 这类平台错误直接展示。
library;

import 'package:nebula_flutter/core/utils/nebula_logger.dart';

/// 将测试连接失败原始错误映射为简洁可执行的用户提示，并记录原始详情到控制台。
///
/// [raw] 为 [TestResult.error]（可能是 DioException message / PlatformException
/// 等原始串）；返回面向用户的中文引导。
String formatTestError(String? raw) {
  final detail = raw ?? '';
  // AR-2：原始详情只经 NebulaLogger 进控制台，且**先脱敏**疑似 Key/鉴权头，
  // 避免第三方端点回显鉴权信息时入日志。界面仍给引导提示。
  const NebulaLogger('CloudProvider').error('[testConnection] ${redactSensitive(detail)}');

  if (detail.isEmpty) return '连接失败，请检查网络后重试';
  final d = detail.toLowerCase();

  // Keychain 平台错误优先级最高：`-34018` 含子串 `401`，须先于状态码判断。
  if (d.contains('-34018') ||
      d.contains('keychain') ||
      d.contains('entitlement')) {
    return '保存失败：macOS 未配置 Keychain 权限（需 keychain-access-groups entitlement）';
  }

  // 状态码匹配需带上下文（`status code 404` / `http 404`），避免裸 `401` 等
  // 命中 `-34018` 这类含数字的错误码误判。
  final statusCode = RegExp(r'status code[^0-9]*(\d{3})|http[^0-9]*(\d{3})');
  final m = statusCode.firstMatch(d);
  final code = m?.group(1) ?? m?.group(2);
  if (code == '404') {
    return '连接失败（404）：请检查所选协议与端点是否匹配，或端点路径是否正确';
  }
  if (code == '401' || code == '403') {
    return '鉴权失败（401/403）：请检查 API Key 是否正确';
  }
  if (code == '400') {
    return '请求无效（400）：请检查协议/模型名是否被该端点支持';
  }
  if (d.contains('validate status') || d.contains('status code')) {
    return '连接失败：服务返回了异常状态码，请检查协议与端点是否匹配';
  }
  if (d.contains('timeout') || d.contains('timed out') || d.contains('网络')) {
    return '连接超时：请检查网络或防火墙是否可达该端点';
  }
  if (d.contains('connection refused') ||
      d.contains('connection failed') ||
      d.contains('unreachable') ||
      d.contains('not reachable')) {
    return '无法连接：请检查端点 URL 是否正确、服务是否可达';
  }
  return '连接失败：请检查端点 URL 与 API Key 是否正确';
}

/// 将保存异常原始错误映射为简洁用户提示，并记录原始详情到控制台。
String formatSaveError(Object? e) {
  final detail = e?.toString() ?? '';
  const NebulaLogger('CloudProvider').error('[save] ${redactSensitive(detail)}');
  if (detail.contains('-34018') ||
      detail.contains('keychain') ||
      detail.contains('entitlement')) {
    return '保存失败：macOS 未配置 Keychain 权限（需 keychain-access-groups entitlement）';
  }
  return '保存失败：请稍后重试';
}

/// 脱敏疑似敏感信息（API Key / Bearer token / x-api-key 头值），防止日志泄露。
String redactSensitive(String s) {
  // 掩码 Bearer/<x-api-key> 后的值。
  final r1 = RegExp(r'(bearer\s+|x-api-key\s*[:=]\s*)([A-Za-z0-9._-]+)', caseSensitive: false);
  var out = s.replaceAllMapped(r1, (m) => '${m.group(1)}[REDACTED]');
  // 掩码裸的 sk- 前缀 Key（OpenAI 风格 / DeepSeek / Anthropic 等）。
  final r2 = RegExp(r'\bsk-[A-Za-z0-9_-]{4,}', caseSensitive: false);
  out = out.replaceAllMapped(r2, (_) => 'sk-[REDACTED]');
  return out;
}
