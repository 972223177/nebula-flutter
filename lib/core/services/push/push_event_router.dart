import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/features/auth/providers/auth_provider.dart';
import 'package:nebula_flutter/core/services/grpc/connection_provider.dart';
import 'package:nebula_flutter/core/services/presence/presence_store.dart';
import 'package:nebula_flutter/core/utils/nebula_logger.dart';
import 'package:nebula_flutter/core/services/push/push_event_dispatcher.dart';

/// 推送事件路由表(Phase 7 S 任务设计决策)。
///
/// ## 路由分工(13 + 2 + 1 = 16 类事件)
///
/// | 类别 | 数量 | 路由位置 |
/// |------|------|----------|
/// | **系统级** | 2 类 | 本 router 主体(全局副作用,跨 Feature) |
/// |   LOGOUT | | → `AuthNotifier.onTokenInvalid（D-07: 服务端推送，不调 user/logout RPC）`(清 Token + 切到未登录态) |
/// |   DISCONNECT | | → `ConnectionNotifier.onServerDisconnected`(切到断连态) |
/// | **Presence** | 1 类 | 本 router 主体(全局内存状态) |
/// |   STATUS_CHANGED | | → `PresenceStore.update`(uid 在线状态变更) |
/// | **业务级** | 13 类 | 各 Feature 的 Notifier 内部 `scopedBuild()` 中 listen |
/// |   CHAT_MESSAGE | | chat_notifier / conversation_list_provider 内部 |
/// |   FRIEND_REQUEST | | contact_notifier 内部 |
/// |   FRIEND_ACCEPTED | | contact_notifier 内部 |
/// |   GROUP_CREATED | | group_notifier 内部 |
/// |   GROUP_INVITED | | group_notifier 内部 |
/// |   GROUP_DISSOLVED | | group_notifier 内部 |
/// |   GROUP_UPDATED | | group_notifier 内部 |
/// |   MEMBER_JOINED | | group_notifier 内部 |
/// |   MEMBER_LEFT | | group_notifier 内部 |
/// |   MEMBER_KICKED | | group_notifier 内部 |
/// |   READ_RECEIPT | | chat_notifier 内部 |
/// |   DELIVERY_ACK | | chat_notifier 内部 |
///
/// ## 为什么业务级由 Notifier 内部 listen?
///
/// - **生命周期对齐**:业务 Notifier(尤其 keepAlive=true 的全局 SSOT)与
///   业务数据生命周期一致,销毁/重建时自动取消/重建订阅
/// - **状态耦合**:业务 push 通常需要立刻修改业务 state(写 Drift),由 Notifier
///   内部处理避免 router 反向调用 Notifier 形成循环依赖
/// - **避免 router 成为上帝类**:13 类业务 push 全部塞进 router 会让 router
///   持有所有 Feature 的 ref,违反"Feature 自包含"架构
///
/// ## 为什么 Presence 由 router 主体?
///
/// - **纯内存全局状态**:`PresenceStore` 不持有 Feature 业务数据,跨 Feature 共享
/// - **路由表稳定**:Presence push 没有复杂业务逻辑(只更新内存),集中管理更清晰
/// - **早期落地**:STATUS_CHANGED 是唯一一类"无 Feature 归属"的 push
class PushEventRouter {
  static final _log = const NebulaLogger('PushEventRouter');

  final PushEventDispatcher _dispatcher;
  final Ref _ref;
  final List<StreamSubscription<dynamic>> _subscriptions = [];

  PushEventRouter(this._ref, this._dispatcher);

  /// 注册所有全局路由(系统级 2 类 + Presence 1 类)。
  ///
  /// 业务级 13 类由各 Feature 的 Notifier 内部 `scopedBuild()` 中 listen
  /// 自行管理生命周期,见类注释。
  ///
  /// 建议在 [AppInit] 中、gRPC 连接建立后调用一次。
  void start() {
    _log.info('注册推送事件全局路由...');

    // 系统级 1/2:LOGOUT → AuthNotifier.onTokenInvalid（D-07: 服务端推送，不调 user/logout RPC）
    _subscriptions.add(
      _dispatcher.onLogout.listen((_) {
        _log.info('收到服务端 LOGOUT,执行登出（sendLogoutRpc=false）');
        _ref.read(authNotifierProvider.notifier).onTokenInvalid();
      }),
    );

    // 系统级 2/2:DISCONNECT → ConnectionNotifier.onServerDisconnected
    _subscriptions.add(
      _dispatcher.onDisconnect.listen((_) {
        _log.info('收到服务端 DISCONNECT,标记连接断开');
        _ref.read(connectionNotifierProvider.notifier).onServerDisconnected();
      }),
    );

    // Presence 1/1:STATUS_CHANGED → PresenceStore.update
    // 跳过该 push 的话,UI 端"在线/离线"角标永远不更新。
    _subscriptions.add(
      _dispatcher.onStatusChanged.listen((payload) {
        _log.debug(
          '收到 STATUS_CHANGED: uid=${payload.uid}, status=${payload.status}',
        );
        _ref.read(presenceStoreProvider).update(
              payload.uid.toInt(),
              payload.status,
            );
      }),
    );

    _log.info(
      '推送事件全局路由注册完成(系统级 2 + Presence 1,合计 ${_subscriptions.length} 条订阅);'
      '业务级 13 类由各 Feature Notifier 内部 listen',
    );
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
/// 依赖 [pushEventDispatcherProvider] / [authNotifierProvider] /
/// [connectionNotifierProvider] / [presenceStoreProvider],
/// Riverpod 在依赖变化或容器销毁时自动 dispose → 取消所有订阅。
final pushEventRouterProvider = Provider<PushEventRouter>((ref) {
  final dispatcher = ref.watch(pushEventDispatcherProvider);
  final router = PushEventRouter(ref, dispatcher);
  ref.onDispose(router.dispose);
  return router;
});

/// 触发 [PushEventRouter.start] 的副作用 Provider。
///
/// 用法(在 `app_init.dart` 中、gRPC 连接建立后):
/// ```dart
/// ref.read(pushEventRouterStartProvider);
/// ```
/// 多次调用 [PushEventRouter.start] 安全的(同一个 [pushEventRouterProvider] 实例)。
/// 但 Provider 默认会被 cache,这里仅作为副作用入口,不应 `watch`。
final pushEventRouterStartProvider = Provider<void>((ref) {
  ref.watch(pushEventRouterProvider).start();
});
