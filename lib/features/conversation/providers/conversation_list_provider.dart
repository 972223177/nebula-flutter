import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nebula_flutter/core/constants/auth_status.dart';
import 'package:nebula_flutter/core/services/grpc/cancel_scope.dart';
import 'package:nebula_flutter/core/services/grpc/compensate_state.dart';
import 'package:nebula_flutter/core/services/local/database_provider.dart';
import 'package:nebula_flutter/core/services/push/push_event_dispatcher.dart';
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart';
import 'package:nebula_flutter/core/models/conversation_model.dart';
import 'package:nebula_flutter/features/conversation/providers/conversation_ops_handler.dart'
    as ops;
import 'package:nebula_flutter/features/conversation/providers/conversation_push_handler.dart';
import 'package:nebula_flutter/features/conversation/providers/conversation_sync_handler.dart';
import 'package:nebula_flutter/core/utils/nebula_logger.dart';
import 'package:nebula_flutter/features/chat/data/repositories/message_repository_provider.dart';
import 'package:nebula_flutter/core/utils/list_content_equality.dart';
import 'package:nebula_flutter/generated/nebula/conversation/conversation.pb.dart';
import 'package:nebula_flutter/generated/nebula/message/message.pb.dart';

// ==========================================================================
// State
// ==========================================================================

sealed class ConversationListState {
  const ConversationListState();
}

class ConvListLoading extends ConversationListState {
  const ConvListLoading();
}

class ConvListLoaded extends ConversationListState {
  final List<ConversationModel> conversations;
  const ConvListLoaded({required this.conversations});
}

class ConvListError extends ConversationListState {
  final String message;
  const ConvListError({required this.message});
}

// 会话渲染相关字段投影(供 .distinctContent 去重用)。
//
// 仅投影影响列表展示的字段(conversationId/type/name/avatarUrl/lastMessagePreview/
// lastMessageTs/unreadCount/lastUpdatedAt)。未读变更、新消息预览、会话名都在此范围;
// createdAt/lastReadMsgId 不投影(不影响列表展示)。字段均为基础可发送类型,可直接
// 跨 isolate。去重网关让"幂等重写相同元数据/重连补偿重拉"不再触发整列表重建。
List<Object?> _convKeys(ConversationModel c) => [
      c.conversationId,
      c.type,
      c.name,
      c.avatarUrl,
      c.lastMessagePreview,
      c.lastMessageTs,
      c.unreadCount,
      c.lastUpdatedAt,
    ];

// ── 缺陷 C-4:页面投影 + item 级订阅 ────────────────────────────────────
//
// 原页面 ref.watch(conversationListProvider) 监听整个 state,任何一条
// 会话变更(未读/预览/时间戳)都触发整页 rebuild(AnimatedSwitcher /
// NebulaRefreshable / 全部可见 tile)。拆为两层订阅:
//   - 页面级:只订阅 [ConvListProjection](ids 顺序 + 加载/错误态),
//     经 select 的 == 判等,ids 未变则整页不 rebuild;
//   - item 级:tile 经 [conversationByIdProvider] 订阅自身模型,
//     仅本会话字段值变化(ConversationModel ==)才重建该 tile。

/// 会话列表页的页面级投影(缺陷 C-4)。
///
/// 值相等:ids 逐项比较(不依赖 List 实例身份),内容未变的 state 重发
/// 不再通知页面依赖。未读/预览等单条内容变更**不改变**本投影——
/// 页面不 rebuild,由 item 级订阅局部刷新。
class ConvListProjection {
  const ConvListProjection({
    required this.ids,
    this.loading = false,
    this.error,
  });

  /// 会话 id 列表(顺序即展示顺序,DAO 保证 lastUpdatedAt DESC)。
  final List<String> ids;

  /// 首屏加载中。
  final bool loading;

  /// 错误信息(非 null 表示加载失败)。
  final String? error;

  bool _idsEquals(List<String> other) {
    if (identical(ids, other)) return true;
    if (ids.length != other.length) return false;
    for (var i = 0; i < ids.length; i++) {
      if (ids[i] != other[i]) return false;
    }
    return true;
  }

  @override
  bool operator ==(Object other) =>
      other is ConvListProjection &&
      loading == other.loading &&
      error == other.error &&
      _idsEquals(other.ids);

  @override
  int get hashCode => Object.hash(loading, error, Object.hashAll(ids));
}

/// 从会话列表 state 投影出页面级订阅的最小事实(缺陷 C-4)。
///
/// 纯函数,便于单测判等语义。
ConvListProjection convListProjection(ConversationListState state) =>
    switch (state) {
      ConvListLoading() => const ConvListProjection(ids: [], loading: true),
      ConvListError(:final message) => ConvListProjection(
          ids: const [],
          error: message,
        ),
      ConvListLoaded(:final conversations) => ConvListProjection(
          ids: [for (final c in conversations) c.conversationId],
        ),
    };

/// 单个会话的 item 级订阅(缺陷 C-4)。
///
/// 列表 state 重发时所有活跃 family 重算,但仅当对应 [ConversationModel]
/// 值变化(全字段 ==,见 core/models/conversation_model.dart)才通知依赖,
/// 未变 tile 不重建。
///
/// 会话不存在(已删除 / 加载未完成)返回 null,调用方需判空兜底。
final conversationByIdProvider = Provider.family<ConversationModel?, String>((
  ref,
  conversationId,
) {
  final state = ref.watch(conversationListProvider);
  return switch (state) {
    ConvListLoaded(:final conversations) => _findById(
        conversations,
        conversationId,
      ),
    _ => null,
  };
});

ConversationModel? _findById(
  List<ConversationModel> conversations,
  String conversationId,
) {
  for (final c in conversations) {
    if (c.conversationId == conversationId) return c;
  }
  return null;
}


// ==========================================================================
// Notifier — 瘦身后只负责 state + stream 订阅 + 协调 handler
// ==========================================================================
//
// 业务逻辑已拆到 3 个 handler:
//   - [conversation_sync_handler]   服务端拉取 + 写库
//   - [conversation_push_handler]   push 事件处理
//   - [conversation_ops_handler]    用户操作(删除)
//
// 铁律:
// 1. build() 中**只**订阅 dao.watchAll(userId) Stream,**不**持有内存副本
// 2. **唯一** state = Loaded(...) 写入点是 Stream 回调
// 3. 写入路径(初始拉取 / push / 用户操作)**只**调 dao.upsert(model),**不**写 state
// 4. 错误状态(Error)由 Service / Handler 异常路径触发
class ConversationListNotifier extends Notifier<ConversationListState>
    with CancelScope<ConversationListState> {
  StreamSubscription<List<ConversationModel>>? _sub;
  final List<StreamSubscription> _pushSubs = [];
  static final _log = const NebulaLogger('ConversationListNotifier');

  /// 同步 dispose 标志(与 [CancelScope] 的延迟取消解耦)。
  ///
  /// [CancelScope] 在 Riverpod 3.x 下为兼容 rebuild→onDispose 语义,把 token
  /// 取消推迟到一个 microtask;因此 `build()` 内 `Future.microtask` 不能再依赖
  /// `token.isCancelled` 在 dispose 后立即为 true。本标志在 `onDispose` 中
  /// **同步**置位,供 build 内排程的异步任务判断 notifier 是否已销毁。

  /// 已上报过的最大 msgId（按会话），单调递增去重。
  final Map<String, int> _lastReportedRead = {};

  /// 当前用户 ID（String 形式），取不到时回退 '0'。
  /// 统一收敛多处 getCurrentUserId 取值到单点(P2-3)。
  String get _userId =>
      ref.read(tokenManagerProvider).getCurrentUserId()?.toString() ?? '0';

  @override
  ConversationListState scopedBuild() {
    // rebuild 复用同一实例,onDispose 会在 rebuild 前同步置 isDisposing=true,
    // 故每次 build 开头重置,确保"非真正 dispose"时标志为 false。
    // 监听鉴权状态——切换用户/登录后触发 rebuild 重新加载数据
    final authStatus = ref.watch(authStatusProvider);
    // 捕获本轮 build 的 token：回调/microtask 用此而非 getter，避免
    // build 重建后 getter 返回新 token 导致 cancel 守卫失效。
    final token = cancelToken;

    // 清理旧订阅(避免 push event 在切用户后泄漏)
    _sub?.cancel();
    for (final s in _pushSubs) {
      s.cancel();
    }
    _pushSubs.clear();

    // 认证判定还在飞（tokenReconnect RPC 在途）：保持 loading 骨架。
    // 若此窗口返回空 ConvListLoaded，页面会先闪「暂无会话」空态、authSucceeded
    // 后再切 shimmer 再切数据——AnimatedSwitcher 双重过渡（启动链路 P1′）。
    if (authStatus == AuthStatus.unknown) {
      return const ConvListLoading();
    }

    // 未登录：跳过数据加载,返回空列表
    if (authStatus == AuthStatus.unauthenticated) {
      ref.onDispose(() {
        _sub?.cancel();
        for (final s in _pushSubs) {
          s.cancel();
        }
        _pushSubs.clear();
      });
      return const ConvListLoaded(conversations: []);
    }

    final userId = _userId;
    final currentUserId = int.tryParse(userId) ?? 0;
    final dao = ref.watch(conversationsDaoProvider);

    // 唯一 state 写入点:Stream 回调
    // DAO watchAll 已保证未读优先 + lastUpdatedAt DESC 输出,无需内存重排。
    // 去重网关:.distinctContent 把"内容未变重发"丢弃在进 state 之前(如重连补偿
    // 重写相同元数据、refresh 拉到相同内容),避免无谓的整列表重建。
    // 注：回调内必须用捕获的 token 而非 getter——scopedBuild 重建后 getter 返回
    // 新 token，旧回调若用 getter 守卫永远为 false（新 token 尚未被 cancel）。
    _sub = dao.watchAll(userId).distinctContent(_convKeys).listen((convs) {
      if (token.isCancelled) return;
      state = ConvListLoaded(conversations: convs);
    });

    // push 事件 → 委派给 handler → 写库 → Stream 推 UI
    final dispatcher = ref.read(pushEventDispatcherProvider);
    _pushSubs.add(
      dispatcher.onChatMessage.listen((msg) {
        handleChatMessage(ref, msg, userId);
      }),
    );
    // 群组 push → 创建/删除会话
    _pushSubs.add(
      dispatcher.onGroupCreated.listen((payload) {
        handleGroupCreated(ref, payload, currentUserId);
      }),
    );
    _pushSubs.add(
      dispatcher.onGroupInvited.listen((payload) {
        handleGroupInvited(ref, payload, currentUserId);
      }),
    );
    _pushSubs.add(
      dispatcher.onGroupDissolved.listen((payload) {
        handleGroupDissolved(ref, payload);
      }),
    );
    // 好友 push → 创建私聊会话
    _pushSubs.add(
      dispatcher.onFriendAccepted.listen((payload) {
        handleFriendAccepted(ref, payload, currentUserId);
      }),
    );

    ref.onDispose(() {
      _sub?.cancel();
      for (final s in _pushSubs) {
        s.cancel();
      }
      _pushSubs.clear();
    });

    // 初始拉取 — 经 fetchAndWrite 单一入口(含 inflight 守卫,Stream 自动推 UI)。
    //
    // 注意:`token.isCancelled` 在 CancelScope 下为**延迟**置位(rebuild→onDispose
    // 语义),不足以在 dispose 后立即拦住本 microtask;改用同步的 [isDisposing]。
    Future.microtask(() {
      if (isDisposing || token.isCancelled) return;
      fetchAndWrite(
        onError: (msg) {
          if (!token.isCancelled) state = ConvListError(message: msg);
        },
      );
    });

    return const ConvListLoading();
  }

  /// 手动刷新(供 UI 下拉刷新/刷新按钮调用)。
  ///
  /// 复用 [fetchAndWrite] 单一入口(含 inflight 守卫);不设置 Loading 状态——
  /// [RefreshIndicator] 自身已有动画反馈。写库后由 Stream 推 UI;若数据未变
  /// 则 Stream 不推、UI 维持当前 Ready 态。返回 `true` 表示成功,`false` 表示失败。
  Future<bool> refresh() async {
    final token = cancelToken;
    if (token.isCancelled) return false;
    final resp = await fetchAndWrite(
      onError: (msg) {
        if (!token.isCancelled) state = ConvListError(message: msg);
      },
    );
    return resp != null;
  }

  /// 聚合「服务端拉取会话列表 → 写库」的单一入口。
  ///
  /// 含 module 级 inflight 守卫([fetchConversations] 内):首屏 build 与
  /// 重连补偿步骤 1 并发触发时只发 **1 次** `repo.list()`,避免重复 RPC。
  /// [onError] 由各场景自行决定语义(首屏填 [ConvListError]、补偿记 errors map)。
  Future<ConvListResp?> fetchAndWrite({
    void Function(String message)? onError,
  }) async {
    final token = cancelToken;
    if (token.isCancelled) return null;
    return fetchConversations(
      ref,
      _userId,
      cancelToken: token,
      onError: onError,
    );
  }

  /// 删除会话(仅删除记录)。
  Future<void> deleteConversation(String conversationId) =>
      ops.deleteConversation(ref, conversationId);

  // ── 会话列表统一拉取入口(首屏 / 刷新 / 重连补偿) ──

  /// 供 ReconnectCompensationService 调用的收尾通知。
  /// 当前无副作用(数据已写库),保留入口为后续补偿状态可观察性预留。
  void onCompensationComplete(CompensateState state) {
    // no-op:补偿流程的每一步已各自写库(Stream 自动推 UI),
    // 不再触发额外的 RPC 拉取以避免重复请求。
  }

  /// **测试专用入口**:绕过 push dispatcher 直接调 push handler。
  ///
  /// 真实路径是 `pushEventDispatcher → onChatMessage.listen → handleChatMessage`。
  /// 测试无法伪造 push(grpcCodecProvider.fake 没真实 isolate),
  /// 直接暴露此方法模拟 push 效果。
  /// 命名为 `debug*` 前缀提示非业务调用,生产代码**禁止**使用。
  Future<void> debugOnChatMessage(ChatMessage msg) => handleChatMessage(
    ref,
    msg,
    _userId,
  );

  // ── 已读上报 ──

  /// 上报指定会话的已读水位（本 Notifier 生命周期与 Home 等长，无 CancelToken 问题）。
  ///
  /// 触发时机：ChatNotifier 进入/退出 ChatPage 时各调一次。
  /// 内部从 messages 表查 `max(msgId)`，经单调递增去重后发 `message/read` RPC。
  /// RPC 是"尽力而为"语义，失败不影响聊天体验。
  Future<void> reportRead(String conversationId) async {
    try {
      final dao = ref.read(messagesDaoProvider);
      final maxMsgId = await dao.getMaxMsgId(conversationId);
      if (maxMsgId <= 0) return;
      if (maxMsgId <= (_lastReportedRead[conversationId] ?? 0)) return;

      final repo = ref.read(messageRepositoryProvider);
      await repo.read(conversationId: conversationId, lastReadMsgId: maxMsgId);
      _lastReportedRead[conversationId] = maxMsgId;
      _log.info('已读上报成功 conv=$conversationId msgId=$maxMsgId');
    } catch (e) {
      _log.warning('已读上报失败 conv=$conversationId: $e');
    }
  }
}

final conversationListProvider =
    NotifierProvider<ConversationListNotifier, ConversationListState>(
      ConversationListNotifier.new,
    );
