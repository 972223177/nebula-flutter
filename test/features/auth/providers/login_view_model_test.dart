import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/features/auth/providers/login_view_model.dart';

void main() {
  group('LoginPageState', () {
    test('LoginPageIdle 应正确构造', () {
      const state = LoginPageIdle();
      expect(state, isA<LoginPageState>());
    });

    test('LoginPageLoading 应正确构造', () {
      const state = LoginPageLoading();
      expect(state, isA<LoginPageState>());
    });

    test('LoginPageError 应包含消息', () {
      const state = LoginPageError('test error');
      expect(state.message, equals('test error'));
      expect(state, isA<LoginPageState>());
    });
  });
}
