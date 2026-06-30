import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/features/auth/providers/register_view_model.dart';

void main() {
  group('RegisterPageState', () {
    test('RegisterPageIdle 应正确构造', () {
      const state = RegisterPageIdle();
      expect(state, isA<RegisterPageState>());
    });

    test('RegisterPageLoading 应正确构造', () {
      const state = RegisterPageLoading();
      expect(state, isA<RegisterPageState>());
    });

    test('RegisterPageError 应包含消息', () {
      const state = RegisterPageError('test error');
      expect(state.message, equals('test error'));
      expect(state, isA<RegisterPageState>());
    });
  });
}
