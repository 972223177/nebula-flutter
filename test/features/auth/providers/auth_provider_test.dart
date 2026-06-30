import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart';

void main() {
  group('AuthState', () {
    test('AuthInitial 应正确构造', () {
      const state = AuthInitial();
      expect(state, isA<AuthState>());
      expect(state, isA<AuthInitial>());
    });

    test('AuthLoading 应正确构造', () {
      const state = AuthLoading();
      expect(state, isA<AuthState>());
    });

    test('AuthUnauthenticated 应正确构造', () {
      const state = AuthUnauthenticated();
      expect(state, isA<AuthState>());
    });

    test('AuthAuthenticated 应正确构造', () {
      const state = AuthAuthenticated();
      expect(state, isA<AuthState>());
    });
  });
}
