import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/features/auth/providers/login_view_model.dart';
import 'auth_view_model_test_helpers.dart';

void main() {
  group('LoginNotifier 防重复点击', () {
    test('连续两次 login 只发起一次 repo.login（重入 guard 生效）', () async {
      final (:container, :repo, :auth) = buildContainer();
      final notifier = container.read(loginViewModelProvider.notifier);

      // 第一次调用同步执行到 await repo.login(...) 后挂起；
      // 第二次调用时 state 已是 Loading，guard 直接 return，不会再次进入登录链路。
      final f1 = notifier.login('u', 'p');
      final f2 = notifier.login('u', 'p');

      repo.loginCompleter.complete('token');
      await Future.delayed(Duration.zero); // 推进到 markAuthenticated 的 await

      // 关键断言：repo.login 成功后、markAuthenticated 完成前必须保持 Loading，
      // 否则该窗口内按钮恢复可点，连点会重入。
      expect(container.read(loginViewModelProvider), isA<LoginPageLoading>());
      expect(repo.loginCallCount, equals(1),
          reason: '重入防护应只发起一次 repo.login');

      auth.completeMark();
      await Future.wait([f1, f2]);
      expect(auth.markCallCount, equals(1));
    });

    test('login 成功后 state 复位为 Idle', () async {
      final (:container, :repo, :auth) = buildContainer();
      final notifier = container.read(loginViewModelProvider.notifier);
      final f = notifier.login('u', 'p');
      repo.loginCompleter.complete('token');
      await Future.delayed(Duration.zero);
      auth.completeMark();
      await f;
      expect(container.read(loginViewModelProvider), isA<LoginPageIdle>());
    });

    test('login 失败进入 Error 状态', () async {
      final (:container, :repo, :auth) = buildContainer();
      final notifier = container.read(loginViewModelProvider.notifier);
      final f = notifier.login('u', 'p');
      repo.loginCompleter.completeError(Exception('boom'));
      await f;
      expect(container.read(loginViewModelProvider), isA<LoginPageError>());
    });
  });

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
    });
  });
}
