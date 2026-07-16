import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/app_exceptions.dart';
import '../../../core/services/grpc/cancel_scope.dart';
import 'auth_provider.dart';

// ==========================================================================
// 注册页状态（页面级，不影响全局 AuthState）
// ==========================================================================

sealed class RegisterPageState {
  const RegisterPageState();
}

class RegisterPageIdle extends RegisterPageState {
  const RegisterPageIdle();
}

class RegisterPageLoading extends RegisterPageState {
  const RegisterPageLoading();
}

class RegisterPageError extends RegisterPageState {
  final String message;
  const RegisterPageError(this.message);
}

// ==========================================================================
// RegisterNotifier
// ==========================================================================

class RegisterNotifier extends Notifier<RegisterPageState> with CancelScope<RegisterPageState> {
  @override
  RegisterPageState scopedBuild() => const RegisterPageIdle();

  Future<void> register({
    required String username,
    required String password,
    required String nickname,
  }) async {
    // 二次防护：链路上已处于注册中则忽略重入。
    if (state is RegisterPageLoading) return;
    state = const RegisterPageLoading();
    try {
      final repo = ref.read(authRepositoryProvider);
      final token = await repo.register(
        username: username,
        password: password,
        nickname: nickname,
        cancelToken: captureToken(),
      );
      // 关键修复：markAuthenticated 完成前保持 Loading，防止成功瞬间连点重入。
      await ref.read(authNotifierProvider.notifier).markAuthenticated(token: token);
      // markAuthenticated 成功后路由跳转会销毁该 autoDispose provider，跳过复位。
      if (ref.mounted) state = const RegisterPageIdle();
    } on ServerException catch (e) {
      state = RegisterPageError(e.message);
    } on UnauthorizedException {
      state = const RegisterPageError('未授权，请稍后重试');
    } catch (e) {
      state = const RegisterPageError('注册失败，请稍后重试');
    }
  }
}

final registerViewModelProvider =
    NotifierProvider.autoDispose<RegisterNotifier, RegisterPageState>(RegisterNotifier.new);
