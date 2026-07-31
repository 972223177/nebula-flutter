import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/features/auth/providers/auth_provider.dart';

/// 为 GoRouter 提供 [Listenable] 桥接，监听 [authNotifierProvider] 变化。
///
/// GoRouter 的 `refreshListenable` 需要 [Listenable]，
/// 而 Riverpod Provider 本身不是 [Listenable]。
/// 本类在 auth 状态变化时通知 GoRouter 重新评估 redirect。
class AuthListenable extends ChangeNotifier {
  AuthListenable(this.ref) {
    final sub = ref.listen(authNotifierProvider, (_, _) => notifyListeners(),
        fireImmediately: true);
    _removeListener = sub.close;
  }

  final Ref ref;
  late final void Function() _removeListener;

  @override
  void dispose() {
    _removeListener();
    super.dispose();
  }
}

/// [AuthListenable] 的 Riverpod Provider。
/// 全局 SSOT，被 GoRouter 持续 watch，与容器同生命周期，不需要 autoDispose。
final authListenableProvider = Provider<AuthListenable>((ref) {
  return AuthListenable(ref);
});
