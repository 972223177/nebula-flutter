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
  bool _mounted = false;

  @override
  LoginPageState build() {
    _mounted = true;
    ref.onDispose(() => _mounted = false);
    return const LoginPageIdle();
  }

  /// 执行登录，直接调用 [AuthRepository]。
  ///
  /// 失败时设置 [LoginPageError]，页面通过 [ref.listen] 消费后不再手动重置——
  /// 下次 login() 调用时 state 变为 Loading 自然覆盖 Error。
  Future<void> login(String username, String password) async {
    state = const LoginPageLoading();
    try {
      final repo = ref.read(authRepositoryProvider);
      final token = await repo.login(username, password);
      if (!_mounted) return; // provider 已 dispose（用户触发了页面弹出）
      state = const LoginPageIdle();
      if (!_mounted) return;
      await ref.read(authNotifierProvider.notifier).markAuthenticated(token: token);
    } on UnauthorizedException {
      state = const LoginPageError('用户名或密码错误');
    } on ServerException catch (e) {
      state = LoginPageError(e.message);
    } catch (e) {
      state = LoginPageError('登录失败，请稍后重试');
    }
  }
}

final loginViewModelProvider =
    NotifierProvider.autoDispose<LoginNotifier, LoginPageState>(LoginNotifier.new);
