import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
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
    if (kIsWeb) {
      _log.info('Web 平台跳过推送事件路由注册（gRPC 不可用）');
      return;
    }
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

    // 业务级：13 类事件暂以日志占位，Phase 2 业务 Notifier 实现后切换为路由
    _subscriptions.add(_dispatcher.onChatMessage.listen((msg) {
      _log.debug('收到 CHAT_MESSAGE: $msg');
    }));
    _subscriptions.add(_dispatcher.onFriendRequest.listen((payload) {
      _log.debug('收到 FRIEND_REQUEST: $payload');
    }));
    _subscriptions.add(_dispatcher.onFriendAccepted.listen((payload) {
      _log.debug('收到 FRIEND_ACCEPTED: $payload');
    }));
    _subscriptions.add(_dispatcher.onGroupCreated.listen((payload) {
      _log.debug('收到 GROUP_CREATED: $payload');
    }));
    _subscriptions.add(_dispatcher.onGroupInvited.listen((payload) {
      _log.debug('收到 GROUP_INVITED: $payload');
    }));
    _subscriptions.add(_dispatcher.onGroupDissolved.listen((payload) {
      _log.debug('收到 GROUP_DISSOLVED: $payload');
    }));
    _subscriptions.add(_dispatcher.onGroupUpdated.listen((payload) {
      _log.debug('收到 GROUP_UPDATED: $payload');
    }));
    _subscriptions.add(_dispatcher.onMemberJoined.listen((payload) {
      _log.debug('收到 MEMBER_JOINED: $payload');
    }));
    _subscriptions.add(_dispatcher.onMemberLeft.listen((payload) {
      _log.debug('收到 MEMBER_LEFT: $payload');
    }));
    _subscriptions.add(_dispatcher.onMemberKicked.listen((payload) {
      _log.debug('收到 MEMBER_KICKED: $payload');
    }));
    _subscriptions.add(_dispatcher.onReadReceipt.listen((payload) {
      _log.debug('收到 READ_RECEIPT: $payload');
    }));
    _subscriptions.add(_dispatcher.onDeliveryAck.listen((payload) {
      _log.debug('收到 DELIVERY_ACK: $payload');
    }));
    _subscriptions.add(_dispatcher.onStatusChanged.listen((payload) {
      _log.debug('收到 STATUS_CHANGED: $payload');
    }));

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
