import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/features/settings/ui/provider_error_hint.dart';

/// Provider 错误用户提示映射测试（Phase 8）。
/// 验证：原始 Exception 不整段展示，按错误类型映射为可执行的引导提示。
void main() {
  group('formatTestError', () {
    test('404 → 引导检查协议/端点匹配', () {
      expect(
        formatTestError(
          'RequestOptions.validateStatus was configured to throw error '
          'for the status code of 404',
        ),
        contains('404'),
      );
      expect(formatTestError('status code 404'), contains('协议'));
    });

    test('401/403 → 引导检查 API Key', () {
      expect(formatTestError('status code 401'), contains('API Key'));
      expect(formatTestError('status code 403'), contains('API Key'));
    });

    test('超时 → 引导检查网络/防火墙', () {
      expect(formatTestError('Connection timed out'), contains('超时'));
    });

    test('连接拒绝/不可达 → 引导检查端点/服务', () {
      expect(formatTestError('Connection refused'), contains('端点'));
      expect(formatTestError('network unreachable'), contains('端点'));
    });

    test('Keychain/entitlement → 引导 macOS 权限', () {
      expect(
        formatTestError('Unexpected security result code -34018 entitlement'),
        contains('Keychain'),
      );
    });

    test('空错误 → 通用重试提示', () {
      expect(formatTestError(null), contains('重试'));
    });
  });

  group('formatSaveError', () {
    test('Keychain 错误 → 引导 macOS 权限', () {
      expect(
        formatSaveError('PlatformException(-34018, A required entitlement)'),
        contains('Keychain'),
      );
    });

    test('其他异常 → 通用重试提示', () {
      expect(formatSaveError('boom'), contains('重试'));
    });

  group('redactSensitive (AR-2 日志脱敏)', () {
    test('Bearer token 应被掩码', () {
      expect(redactSensitive('Authorization: Bearer sk-secret123'), contains('[REDACTED]'));
      expect(redactSensitive('Authorization: Bearer sk-secret123'), isNot(contains('sk-secret123')));
    });

    test('x-api-key 头值应被掩码', () {
      expect(redactSensitive('x-api-key: sk-ant-secret'), contains('[REDACTED]'));
      expect(redactSensitive('x-api-key: sk-ant-secret'), isNot(contains('sk-ant-secret')));
    });

    test('裸 sk- 前缀 Key 应被掩码', () {
      expect(redactSensitive('http 401 sk-abcdefgh'), contains('sk-[REDACTED]'));
      expect(redactSensitive('http 401 sk-abcdefgh'), isNot(contains('sk-abcdefgh')));
    });

    test('无敏感信息应原样保留', () {
      expect(redactSensitive('status code 404'), 'status code 404');
    });
  });
  });
}
