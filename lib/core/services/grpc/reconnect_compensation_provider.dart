import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'compensation/compensation_steps.dart';
import 'connection_provider.dart';
import 'reconnect_compensation_service.dart';

/// [ReconnectCompensationService] 单例 Provider。
///
/// 依赖 [grpcConnectionProvider] 的重连事件流 + [compensationStepsProvider]
/// 的步骤列表，Riverpod 在依赖变化或容器销毁时自动 dispose
/// -> 调用 [ReconnectCompensationService.dispose] 取消订阅。
final reconnectCompensationServiceProvider =
    Provider<ReconnectCompensationService>((ref) {
      final connection = ref.watch(grpcConnectionProvider);
      final steps = ref.watch(compensationStepsProvider);
      final service = ReconnectCompensationService(
        ref.container,
        connection.onReconnectSuccess,
        steps,
      );
      ref.onDispose(service.dispose);
      return service;
    });

/// 触发 [ReconnectCompensationService.start] 的副作用 Provider。
///
/// 用法（在 `app_init.dart` 中、gRPC 连接建立后）：
/// ```dart
/// ref.read(reconnectCompensationStartProvider);
/// ```
/// 多次调用 [ReconnectCompensationService.start] 安全的（内部判空），
/// 但 Provider 默认会被 cache，这里仅作为副作用入口，不应 `watch`。
final reconnectCompensationStartProvider = Provider<void>((ref) {
  ref.watch(reconnectCompensationServiceProvider).start();
});
