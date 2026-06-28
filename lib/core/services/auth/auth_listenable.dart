import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../features/auth/providers/auth_provider.dart';

/// 为 GoRouter 提供 [Listenable] 桥接，监听 [authNotifierProvider] 变化。
///
/// GoRouter 的 `refreshListenable` 需要 [Listenable]，
/// 而 Riverpod Provider 本身不是 [Listenable]。
/// 本类在 auth 状态变化时通知 GoRouter 重新评估 redirect。
///
/// 仅在值真正变化时通知，避免同值重复触发导致页面闪重建。
class AuthListenable extends ChangeNotifier {
  AuthListenable(this.ref) {
    final sub = ref.listen(authNotifierProvider, (prev, next) {
      if (identical(prev, next)) return;
      notifyListeners();
    });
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
final authListenableProvider = Provider.autoDispose<AuthListenable>((ref) {
  return AuthListenable(ref);
});
