import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/app_exceptions.dart';
import '../data/repositories/auth_repository.dart';
import 'auth_provider.dart';

// ==========================================================================
// 登录页状态（页面级，不影响全局 AuthState）
// ==========================================================================

sealed class LoginPageState {
  const LoginPageState();
}

class LoginPageIdle extends LoginPageState {
  const LoginPageIdle();
}

class LoginPageLoading extends LoginPageState {
  const LoginPageLoading();
}

class LoginPageError extends LoginPageState {
  final String message;
  const LoginPageError(this.message);
}

// ==========================================================================
// LoginNotifier
// ==========================================================================

class LoginNotifier extends Notifier<LoginPageState> {
  @override
  LoginPageState build() => const LoginPageIdle();

  /// 执行登录，直接调用 [AuthRepository]。
  ///
  /// 失败时设置 [LoginPageError]，页面通过 [ref.listen] 消费后不再手动重置——
  /// 下次 login() 调用时 state 变为 Loading 自然覆盖 Error。
  Future<void> login(String username, String password) async {
    state = const LoginPageLoading();
    try {
      final repo = ref.read(authRepositoryProvider);
      await repo.login(username, password);
      // 成功后重置为 Idle，再标记已认证（markAuthenticated 会触发路由跳转）。
      // 必须在跳转前重置，否则 state 残留 Loading 导致下次打开按钮卡死。
      state = const LoginPageIdle();
      ref.read(authNotifierProvider.notifier).markAuthenticated();
    } on UnauthorizedException {
      state = const LoginPageError('用户名或密码错误');
    } catch (e) {
      state = LoginPageError('$e');
    }
  }
}

final loginViewModelProvider =
    NotifierProvider.autoDispose<LoginNotifier, LoginPageState>(LoginNotifier.new);
