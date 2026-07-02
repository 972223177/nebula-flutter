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
/// - 简单可靠的方案:ChatPage 生命周期内把 conversationId 推入全局
///   Set,dispose 时移除。
///
/// 线程安全:Dart 单线程事件循环,Set 读写无并发问题。
class ActiveChatRegistry {
  ActiveChatRegistry._();

  static final _activeConversationIds = <String>{};

  /// 当前正在 chat 页面浏览的会话 id 集合(线程安全由 Dart 单线程保证)。
  static Set<String> get activeIds => Set.unmodifiable(_activeConversationIds);

  /// 注册一个活跃 chat 会话(由 ChatPage.initState 调用)。
  static void register(String conversationId) {
    _activeConversationIds.add(conversationId);
  }

  /// 注销一个 chat 会话(由 ChatPage.dispose 调用)。
  static void unregister(String conversationId) {
    _activeConversationIds.remove(conversationId);
  }

  /// 判断指定会话是否正在被用户浏览。
  ///
  /// 该判断在 push 路径([ConversationListNotifier._onChatMessage])中
  /// 用于决定是否跳过未读累加。
  static bool isActive(String conversationId) =>
      _activeConversationIds.contains(conversationId);

  /// 测试用 — 重置注册表。
  static void reset() {
    _activeConversationIds.clear();
  }
}
