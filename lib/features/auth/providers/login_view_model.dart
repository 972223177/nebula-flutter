import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/app_exceptions.dart';
import '../../../core/services/grpc/cancel_scope.dart';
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
    // 二次防护：链路上已处于登录中则忽略重入，即使 UI 层禁用失效也能防止重复请求。
    if (state is LoginPageLoading) return;
    state = const LoginPageLoading();
    try {
      final repo = ref.read(authRepositoryProvider);
      final token = await repo.login(username, password, cancelToken: captureToken());
      // 关键修复：markAuthenticated（含全局认证态切换与路由跳转）完成前保持 Loading，
      // 避免成功瞬间到页面销毁之间按钮短暂恢复可点导致连点重入。
      await ref.read(authNotifierProvider.notifier).markAuthenticated(token: token);
      // markAuthenticated 成功后路由跳转会销毁该 autoDispose provider，
      // 此时 ref 已失效，跳过复位避免 "use Ref after disposed"。
      if (ref.mounted) state = const LoginPageIdle();
    } on UnauthorizedException {
      state = const LoginPageError('用户名或密码错误');
    } on ServerException catch (e) {
      state = LoginPageError(e.message);
    } catch (e) {
      state = const LoginPageError('登录失败，请稍后重试');
    }
  }
}

final loginViewModelProvider =
    NotifierProvider.autoDispose<LoginNotifier, LoginPageState>(LoginNotifier.new);
