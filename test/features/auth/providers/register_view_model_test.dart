import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/features/auth/providers/register_view_model.dart';
import 'auth_view_model_test_helpers.dart';

void main() {
  group('RegisterNotifier 防重复点击', () {
    test('连续两次 register 只发起一次 repo.register（重入 guard 生效）', () async {
      final (:container, :repo, :auth) = buildContainer();
      final notifier = container.read(registerViewModelProvider.notifier);

      final f1 = notifier.register(username: 'u', password: 'p', nickname: 'n');
      final f2 = notifier.register(username: 'u', password: 'p', nickname: 'n');

      repo.registerCompleter.complete('token');
      await Future.delayed(Duration.zero);

      expect(container.read(registerViewModelProvider), isA<RegisterPageLoading>());
      expect(repo.registerCallCount, equals(1),
          reason: '重入防护应只发起一次 repo.register');

      auth.completeMark();
      await Future.wait([f1, f2]);
      expect(auth.markCallCount, equals(1));
    });

    test('register 成功后 state 复位为 Idle', () async {
      final (:container, :repo, :auth) = buildContainer();
      final notifier = container.read(registerViewModelProvider.notifier);
      final f = notifier.register(username: 'u', password: 'p', nickname: 'n');
      repo.registerCompleter.complete('token');
      await Future.delayed(Duration.zero);
      auth.completeMark();
      await f;
      expect(container.read(registerViewModelProvider), isA<RegisterPageIdle>());
    });

    test('register 失败进入 Error 状态', () async {
      final (:container, :repo, :auth) = buildContainer();
      final notifier = container.read(registerViewModelProvider.notifier);
      final f = notifier.register(username: 'u', password: 'p', nickname: 'n');
      repo.registerCompleter.completeError(Exception('boom'));
      await f;
      expect(container.read(registerViewModelProvider), isA<RegisterPageError>());
    });
  });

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
