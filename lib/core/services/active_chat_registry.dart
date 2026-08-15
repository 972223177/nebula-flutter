import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/services/auth/auth_port.dart';

/// 当前活跃 chat 页面注册表。
///
/// 用途:push 事件到达 [ConversationListNotifier] 时,需要判断"该 push
/// 对应的 conversationId 是否正在被用户阅读",如果是则**不**累加未读数。
///
/// 设计原因:
/// - [chatNotifierProvider] 是 family,ConversationListNotifier 无法
///   知道"当前 family 有哪些实例在屏"(Riverpod 内部 family 索引
///   不对外暴露)。
/// - GoRouter 的 [GoRouterState] 也无法在 push 回调里同步查询(go
///   在 push 之后才提交)。
/// - 简单可靠的方案:ChatPage 生命周期内把 conversationId 推入 Notifier
///   state,dispose 时移除。
///
/// 线程安全:Dart 单线程事件循环,Set 读写无并发问题。
///
/// Riverpod 设计:
/// - watch [authStatusProvider] 在 build() 中:用户切换时自动重建为空的 Set,
///   消除旧 `static Set` 跨用户残留的问题(B-7)。
class ActiveChatRegistryNotifier extends Notifier<Set<String>> {
  @override
  Set<String> build() {
    // 监听认证状态变化流:用户切换/登出时自动重建为空,无需手动 reset。
    ref.watch(authStatusStreamPortProvider);
    return {};
  }

  /// 注册一个活跃 chat 会话(由 ChatPage.initState 调用)。
  ///
  /// best-effort：provider 已卸载（极快退出会话等边界场景）时静默忽略，
  /// 用 [Ref.mounted] 守卫替代 try-catch，避免吞掉真正的编程错误。
  void register(String conversationId) {
    if (!ref.mounted) return;
    state = {...state, conversationId};
  }

  /// 注销一个 chat 会话(由 ChatPage.dispose 调用)。
  ///
  /// best-effort：provider 已卸载时静默忽略（同 [register]）。
  void unregister(String conversationId) {
    if (!ref.mounted) return;
    state = {...state}..remove(conversationId);
  }

  /// 判断指定会话是否正在被用户浏览。
  bool isActive(String conversationId) => state.contains(conversationId);
}

final activeChatRegistryProvider =
    NotifierProvider<ActiveChatRegistryNotifier, Set<String>>(
  ActiveChatRegistryNotifier.new,
);
