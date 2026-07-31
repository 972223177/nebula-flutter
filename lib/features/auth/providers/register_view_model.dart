import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/error/app_exceptions.dart';
import 'package:nebula_flutter/core/services/grpc/cancel_scope.dart';
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart';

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
  }) => withCancel((token) async {
    if (state is RegisterPageLoading) return;
    state = const RegisterPageLoading();
    try {
      final repo = ref.read(authRepositoryProvider);
      final tokenStr = await repo.register(
        username: username,
        password: password,
        nickname: nickname,
        cancelToken: token,
      );
      await ref.read(authNotifierProvider.notifier).markAuthenticated(token: tokenStr);
      if (ref.mounted) state = const RegisterPageIdle();
    } on ServerException catch (e) {
      state = RegisterPageError(e.message);
    } on UnauthorizedException {
      state = const RegisterPageError('未授权，请稍后重试');
    } catch (e) {
      state = const RegisterPageError('注册失败，请稍后重试');
    }
  });
}

final registerViewModelProvider =
    NotifierProvider.autoDispose<RegisterNotifier, RegisterPageState>(RegisterNotifier.new);
