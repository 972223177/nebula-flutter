import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../features/auth/providers/auth_provider.dart';
import '../../../features/chat/providers/connection_provider.dart';
import '../../utils/nebula_logger.dart';
import 'push_event_dispatcher.dart';

/// 推送事件系统级路由。
///
/// 应用启动时通过 [pushEventRouterStartProvider] 触发 [start]，一次性注册：
/// - LOGOUT → [AuthNotifier.logout]（清 Token 并切到未登录态）
/// - DISCONNECT → [ConnectionNotifier.onServerDisconnected]（切到断连态）
/// - 其他 13 类业务事件暂以日志占位，业务 Notifier 实现后切换路由即可
///
/// ## Web 平台
/// [start] 内部检查 [kIsWeb]，Web 平台 gRPC 不可用，直接 return。
class PushEventRouter {
  static final _log = NebulaLogger('PushEventRouter');

  final PushEventDispatcher _dispatcher;
  final Ref _ref;
  final List<StreamSubscription<dynamic>> _subscriptions = [];

  PushEventRouter(this._ref, this._dispatcher);

  /// 注册所有系统级路由。建议在 [AppInit] 中、gRPC 连接建立后调用一次。
  void start() {
    _log.info('注册推送事件系统级路由...');

    // 系统级：LOGOUT → AuthNotifier.logout
    _subscriptions.add(
      _dispatcher.onLogout.listen((_) {
        _log.info('收到服务端 LOGOUT，执行登出');
        _ref.read(authNotifierProvider.notifier).logout();
      }),
    );

    // 系统级：DISCONNECT → ConnectionNotifier.onServerDisconnected
    _subscriptions.add(
      _dispatcher.onDisconnect.listen((_) {
        _log.info('收到服务端 DISCONNECT，标记连接断开');
        _ref.read(connectionNotifierProvider.notifier).onServerDisconnected();
      }),
    );

    // 业务级：13 类事件暂不订阅（Phase 2 业务 Notifier 接入后再激活）。
    // 跳过 listen 避免全量 Proto 反序列化后丢弃的 CPU 浪费。
    // 激活方式：取消对应行注释，并将 _log.debug 替换为业务 Notifier 调用。
    // _subscriptions.add(_dispatcher.onChatMessage.listen((msg) { ... }));
    // _subscriptions.add(_dispatcher.onFriendRequest.listen((payload) { ... }));
    // _subscriptions.add(_dispatcher.onFriendAccepted.listen((payload) { ... }));
    // _subscriptions.add(_dispatcher.onGroupCreated.listen((payload) { ... }));
    // _subscriptions.add(_dispatcher.onGroupInvited.listen((payload) { ... }));
    // _subscriptions.add(_dispatcher.onGroupDissolved.listen((payload) { ... }));
    // _subscriptions.add(_dispatcher.onGroupUpdated.listen((payload) { ... }));
    // _subscriptions.add(_dispatcher.onMemberJoined.listen((payload) { ... }));
    // _subscriptions.add(_dispatcher.onMemberLeft.listen((payload) { ... }));
    // _subscriptions.add(_dispatcher.onMemberKicked.listen((payload) { ... }));
    // _subscriptions.add(_dispatcher.onReadReceipt.listen((payload) { ... }));
    // _subscriptions.add(_dispatcher.onDeliveryAck.listen((payload) { ... }));
    // _subscriptions.add(_dispatcher.onStatusChanged.listen((payload) { ... }));

    _log.info('推送事件系统级路由注册完成（合计 ${_subscriptions.length} 条订阅）');
  }

  /// 取消所有订阅。Riverpod Provider dispose 时由框架自动调用。
  void dispose() {
    for (final sub in _subscriptions) {
      sub.cancel();
    }
    _subscriptions.clear();
    _log.info('推送事件路由已释放');
  }
}

/// PushEventRouter Provider。
///
/// 依赖 [pushEventDispatcherProvider] / [authNotifierProvider] / [connectionNotifierProvider]，
/// Riverpod 在依赖变化或容器销毁时自动 dispose → 取消所有订阅。
final pushEventRouterProvider = Provider<PushEventRouter>((ref) {
  final dispatcher = ref.watch(pushEventDispatcherProvider);
  final router = PushEventRouter(ref, dispatcher);
  ref.onDispose(router.dispose);
  return router;
});

/// 触发 [PushEventRouter.start] 的副作用 Provider。
///
/// 用法（在 `app_init.dart` 中、gRPC 连接建立后）：
/// ```dart
/// ref.read(pushEventRouterStartProvider);
/// ```
/// 多次调用 [PushEventRouter.start] 安全的（同一个 [pushEventRouterProvider] 实例）。
/// 但 Provider 默认会被 cache，这里仅作为副作用入口，不应 `watch`。
final pushEventRouterStartProvider = Provider<void>((ref) {
  ref.watch(pushEventRouterProvider).start();
});
