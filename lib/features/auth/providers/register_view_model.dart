import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/repositories/auth_repository.dart';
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

class RegisterNotifier extends Notifier<RegisterPageState> {
  @override
  RegisterPageState build() => const RegisterPageIdle();

  /// 执行注册，直接调用 [AuthRepository]。
  ///
  /// 失败时设置 [RegisterPageError]，页面通过 [ref.listen] 消费后不再手动重置——
  /// 下次 register() 调用时 state 变为 Loading 自然覆盖 Error。
  Future<void> register({
    required String username,
    required String password,
    required String nickname,
  }) async {
    state = const RegisterPageLoading();
    try {
      final repo = ref.read(authRepositoryProvider);
      await repo.register(
        username: username,
        password: password,
        nickname: nickname,
      );
      // 成功后重置为 Idle，再标记已认证（markAuthenticated 会触发路由跳转）。
      // 必须在跳转前重置，否则 state 残留 Loading 导致下次打开按钮卡死。
      state = const RegisterPageIdle();
      ref.read(authNotifierProvider.notifier).markAuthenticated();
    } catch (e) {
      state = RegisterPageError('$e');
    }
  }
}

final registerViewModelProvider =
    NotifierProvider.autoDispose<RegisterNotifier, RegisterPageState>(RegisterNotifier.new);
