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
  bool _mounted = false;

  @override
  RegisterPageState build() {
    _mounted = true;
    ref.onDispose(() => _mounted = false);
    return const RegisterPageIdle();
  }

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
      final token = await repo.register(
        username: username,
        password: password,
        nickname: nickname,
      );
      if (!_mounted) return; // provider 已 dispose（用户触发了页面弹出）
      state = const RegisterPageIdle();
      if (!_mounted) return;
      await ref.read(authNotifierProvider.notifier).markAuthenticated(token: token);
    } catch (e) {
      state = const RegisterPageError('注册失败，请稍后重试');
    }
  }
}

final registerViewModelProvider =
    NotifierProvider.autoDispose<RegisterNotifier, RegisterPageState>(RegisterNotifier.new);
