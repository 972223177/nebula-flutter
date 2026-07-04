import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nebula_flutter/core/constants/auth_status.dart';
import 'package:nebula_flutter/core/services/grpc/cancel_scope.dart';
import 'package:nebula_flutter/core/services/grpc/compensate_state.dart';
import 'package:nebula_flutter/core/services/local/database_provider.dart';
import 'package:nebula_flutter/core/services/push/push_event_dispatcher.dart';
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart';
import 'package:nebula_flutter/features/conversation/data/models/conversation_model.dart';
import 'package:nebula_flutter/features/conversation/providers/conversation_ops_handler.dart'
    as ops;
import 'package:nebula_flutter/features/conversation/providers/conversation_push_handler.dart';
import 'package:nebula_flutter/features/conversation/providers/conversation_sync_handler.dart';
import 'package:nebula_flutter/core/utils/nebula_logger.dart';
import 'package:nebula_flutter/features/chat/data/repositories/message_repository_provider.dart';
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
  static final _log = NebulaLogger('ConversationListNotifier');

  /// 已上报过的最大 msgId（按会话），单调递增去重。
  final Map<String, int> _lastReportedRead = {};

  @override
  ConversationListState scopedBuild() {
    // 监听鉴权状态——切换用户/登录后触发 rebuild 重新加载数据
    final authStatus = ref.watch(authStatusProvider);

    // 清理旧订阅(避免 push event 在切用户后泄漏)
    _sub?.cancel();
    for (final s in _pushSubs) {
      s.cancel();
    }
    _pushSubs.clear();

    // 未登录：跳过数据加载,返回空列表
    if (authStatus != AuthStatus.authenticated) {
      ref.onDispose(() {
        _sub?.cancel();
        for (final s in _pushSubs) {
          s.cancel();
        }
        _pushSubs.clear();
      });
      return const ConvListLoaded(conversations: []);
    }

    final userId =
        ref.read(tokenManagerProvider).getCurrentUserId()?.toString() ?? '0';
    final currentUserId =
        ref.read(tokenManagerProvider).getCurrentUserId() ?? 0;
    final dao = ref.watch(conversationsDaoProvider);

    // 唯一 state 写入点:Stream 回调
    // DAO watchAll 已保证未读优先 + lastUpdatedAt DESC 输出,无需内存重排。
    _sub = dao.watchAll(userId).listen((convs) {
      if (cancelToken.isCancelled) return;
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

    // 初始拉取 — 委派给 handler(Stream 自动推 UI,不写 state)
    // CancelScope mixin 已自动创建 cancelToken,同时管理 build/refresh 的令牌生命周期。
    Future.microtask(() {
      if (cancelToken.isCancelled) return;
      fetchAndWriteConversations(
        ref,
        userId,
        cancelToken: cancelToken,
        isBackground: false,
        onError: (msg) {
          if (!cancelToken.isCancelled) state = ConvListError(message: msg);
        },
      );
    });

    return const ConvListLoading();
  }

  /// 手动刷新(供 UI 下拉刷新/刷新按钮调用)。
  ///
  /// 不设置 Loading 状态——[RefreshIndicator] 自身已有动画反馈。
  /// 写库后由 Stream 推 UI;若数据未变则 Stream 不推、UI 维持当前 Ready 态。
  /// 返回 `true` 表示成功,`false` 表示失败(驱动 [RefreshButton] 动画)。
  Future<bool> refresh() async {
    if (cancelToken.isCancelled) return false;
    final userId =
        ref.read(tokenManagerProvider).getCurrentUserId()?.toString() ?? '0';
    // CancelScope mixin 已管理 cancelToken 生命周期,直接复用。
    return refreshConversations(
      ref,
      userId,
      cancelToken: cancelToken,
      isBackground: false,
      onError: (msg) {
        if (!cancelToken.isCancelled) state = ConvListError(message: msg);
      },
    );
  }

  /// 删除会话(仅删除记录)。
  Future<void> deleteConversation(String conversationId) =>
      ops.deleteConversation(ref, conversationId);

  // ── ReconnectCompensationService 入口 ──

  /// 供 ReconnectCompensationService 调用。
  /// 数据已由 service 拉好,这里只**写库**(避免再调一次 RPC)。
  /// Stream 推 UI 自动反映新数据。
  Future<void> onConversationsFetched(ConvListResp resp) async {
    final userId =
        ref.read(tokenManagerProvider).getCurrentUserId()?.toString() ?? '0';
    await writeConvListResp(ref, resp, userId);
  }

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
    ref.read(tokenManagerProvider).getCurrentUserId()?.toString() ?? '0',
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
