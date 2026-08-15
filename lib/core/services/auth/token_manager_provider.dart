import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/services/app_init.dart';
import 'package:nebula_flutter/core/services/auth/token_manager.dart';

/// 全局 TokenManager（[AppInit.tokenManager]）Provider。
///
/// 2026-08-15 从 `features/auth/providers/auth_provider.dart` 下沉至 core：
/// [TokenManager] 本就是 core 类，Provider 定义下沉后，core 的 grpc 层
/// （token 注入到 metadata）不再依赖 feature/auth。
final tokenManagerProvider = Provider<TokenManager>((ref) {
  return AppInit.tokenManager;
});
