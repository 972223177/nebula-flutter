import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/auth/token_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late SharedPreferences prefs;
  late TokenManager tokenManager;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    tokenManager = TokenManager(prefs);
  });

  group('TokenManager', () {
    test('hasToken 返回 false（无 Token 时）', () {
      expect(tokenManager.hasToken(), isFalse);
    });

    test('saveToken 后 getToken 返回相同值', () async {
      await tokenManager.saveToken('test-token-123');
      expect(tokenManager.getToken(), equals('test-token-123'));
    });

    test('saveToken 后 hasToken 返回 true', () async {
      await tokenManager.saveToken('test-token-123');
      expect(tokenManager.hasToken(), isTrue);
    });

    test('clearToken 后 getToken 返回 null', () async {
      await tokenManager.saveToken('test-token-123');
      await tokenManager.clearToken();
      expect(tokenManager.getToken(), isNull);
    });

    test('clearToken 后 hasToken 返回 false', () async {
      await tokenManager.saveToken('test-token-123');
      await tokenManager.clearToken();
      expect(tokenManager.hasToken(), isFalse);
    });

    test('isTokenExpired 在没有保存时间时返回 true', () {
      expect(tokenManager.isTokenExpired(), isTrue);
    });

    test('isTokenExpired 在刚保存 Token 后返回 false', () async {
      await tokenManager.saveToken('test-token-123');
      expect(tokenManager.isTokenExpired(), isFalse);
    });

    test('Token 7 天滑动过期检测 — 保存后 6 天未过期', () async {
      // saveToken 保存当前时间戳
      await tokenManager.saveToken('test-token-123');

      // 模拟 6 天前的时间
      final sixDaysAgo = DateTime.now().millisecondsSinceEpoch - const Duration(days: 6).inMilliseconds;
      await prefs.setInt('auth_token_saved_at', sixDaysAgo);

      expect(tokenManager.isTokenExpired(), isFalse);
    });

    test('Token 7 天滑动过期检测 — 保存后 8 天过期', () async {
      await tokenManager.saveToken('test-token-123');

      // 模拟 8 天前的时间
      final eightDaysAgo = DateTime.now().millisecondsSinceEpoch - const Duration(days: 8).inMilliseconds;
      await prefs.setInt('auth_token_saved_at', eightDaysAgo);

      expect(tokenManager.isTokenExpired(), isTrue);
    });

    test('保存多个 Token 后 getToken 返回最新的', () async {
      await tokenManager.saveToken('token-1');
      await tokenManager.saveToken('token-2');
      expect(tokenManager.getToken(), equals('token-2'));
    });
  });
}
