import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/app_exceptions.dart';
import '../../../core/services/grpc/cancel_scope.dart';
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

class LoginNotifier extends Notifier<LoginPageState> with CancelScope<LoginPageState> {
  @override
  LoginPageState scopedBuild() => const LoginPageIdle();

  Future<void> login(String username, String password) async {
    state = const LoginPageLoading();
    try {
      final repo = ref.read(authRepositoryProvider);
      final token = await repo.login(username, password, cancelToken: cancelToken);
      state = const LoginPageIdle();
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
