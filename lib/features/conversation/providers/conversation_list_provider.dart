import 'dart:async';

import '../../../core/services/grpc/cancel_token.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nebula_flutter/core/constants/auth_status.dart';
import 'package:nebula_flutter/core/error/app_exceptions.dart';
import 'package:nebula_flutter/core/services/grpc/reconnect_compensation_service.dart';
import 'package:nebula_flutter/features/auth/providers/token_service.dart';
import 'package:nebula_flutter/core/services/local/database_provider.dart';
import 'package:nebula_flutter/core/services/push/push_event_dispatcher.dart';
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart';
import 'package:nebula_flutter/features/contact/providers/contact_notifier.dart';
import 'package:nebula_flutter/features/conversation/data/conversation_id_utils.dart';
import 'package:nebula_flutter/features/conversation/data/models/conversation_model.dart';
import 'package:nebula_flutter/features/conversation/data/repositories/conversation_repository_provider.dart';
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
// Notifier — SSOT 写法
// ==========================================================================
//
// 铁律:
// 1. build() 中**只**订阅 dao.watchAll(userId) Stream,**不**持有内存副本
// 2. **唯一** state = Loaded(...) 写入点是 Stream 回调
// 3. 写入路径(初始拉取 / push / 用户操作)**只**调 dao.upsert(model),**不**写 state
// 4. 错误状态(Error)由 Repository 异常路径触发
class ConversationListNotifier extends Notifier<ConversationListState> {
  StreamSubscription<List<ConversationModel>>? _sub;
  final List<StreamSubscription> _pushSubs = [];
  bool _disposed = false;

  @override
  ConversationListState build() {
    // 监听鉴权状态——切换用户/登录后触发 rebuild 重新加载数据
    final authStatus = ref.watch(authStatusProvider);
    _disposed = false;

    // 清理旧订阅(避免 push event 在切用户后泄漏)
    _sub?.cancel();
    for (final s in _pushSubs) {
      s.cancel();
    }
    _pushSubs.clear();

    // 未登录：跳过数据加载,返回空列表
    if (authStatus != AuthStatus.authenticated) {
      ref.onDispose(() {
        _disposed = true;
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
    final dao = ref.watch(conversationsDaoProvider);

    // 唯一 state 写入点:Stream 回调
    _sub = dao.watchAll(userId).listen((convs) {
      if (_disposed) return;
      final sorted = _sortConversations(convs);
      state = ConvListLoaded(conversations: sorted);
    });

    // push 事件 → 写库 → Stream 推 UI
    final dispatcher = ref.read(pushEventDispatcherProvider);
    _pushSubs.add(dispatcher.onChatMessage.listen((msg) {
      _onChatMessage(msg, userId);
    }));
    _pushSubs.add(dispatcher.onReadReceipt.listen((payload) {
      _onReadReceipt(payload, userId);
    }));

    ref.onDispose(() {
      _disposed = true;
      _sub?.cancel();
      for (final s in _pushSubs) {
        s.cancel();
      }
      _pushSubs.clear();
    });

    // 初始拉取 — 写库,Stream 自动推 UI(不写 state)
    Future.microtask(() => _fetchFromServer(userId, isBackground: false));

    return const ConvListLoading();
  }

  /// 排序:未读优先 → lastUpdatedAt DESC
  List<ConversationModel> _sortConversations(List<ConversationModel> list) {
    final sorted = [...list];
    sorted.sort((a, b) {
      if (a.unreadCount > 0 && b.unreadCount == 0) return -1;
      if (a.unreadCount == 0 && b.unreadCount > 0) return 1;
      return b.lastUpdatedAt.compareTo(a.lastUpdatedAt);
    });
    return sorted;
  }

  Future<bool> _fetchFromServer(String userId,
      {bool isBackground = false}) async {
    try {
      final repo = ref.read(conversationRepositoryProvider);
      final resp = await repo.list(cancelToken: CancelToken());
      final dao = ref.read(conversationsDaoProvider);
      final currentUserId = int.parse(userId);

      // 保留当前未读计数(防止服务端拉回时未读被清零)
      final Map<String, int> cachedUnread = {};
      final currentState = state;
      if (currentState is ConvListLoaded) {
        for (final c in currentState.conversations) {
          if (c.unreadCount > 0) cachedUnread[c.conversationId] = c.unreadCount;
        }
      }

      for (final pb in resp.conversations) {
        await dao.upsert(ConversationModel.fromProto(
          pb,
          userId: currentUserId,
          unreadCount: cachedUnread[pb.conversationId] ?? 0,
        ));
      }
      return true;
    } on UnauthorizedException {
      TokenService.route(ref);
      if (!isBackground && !_disposed) {
        state = ConvListError(message: '未授权，请重新登录');
      }
      return false;
    } catch (e) {
      if (!isBackground && !_disposed) {
        state = ConvListError(message: '$e');
      }
      return false;
    }
  }

  void _onChatMessage(ChatMessage msg, String userId) {
    final dao = ref.read(conversationsDaoProvider);
    final currentUserId = int.parse(userId);
    final currentState = state;

    // 从当前 state 找已有会话(用于保留 unreadCount 累加)
    ConversationModel? existing;
    if (currentState is ConvListLoaded) {
      for (final c in currentState.conversations) {
        if (c.conversationId == msg.conversationId) {
          existing = c;
          break;
        }
      }
    }

    final updated = existing?.copyWith(
          lastMessagePreview: msg.content,
          lastMessageTs: msg.serverTs.toInt(),
          lastUpdatedAt: msg.serverTs.toInt(),
          unreadCount: existing.unreadCount + 1,
        ) ??
        ConversationModel(
          conversationId: msg.conversationId,
          userId: currentUserId,
          type: 'single',
          name: _resolvePeerName(msg.conversationId, currentUserId),
          lastMessagePreview: msg.content,
          lastMessageTs: msg.serverTs.toInt(),
          lastUpdatedAt: msg.serverTs.toInt(),
          unreadCount: 1,
        );

    dao.upsert(updated);
  }

  /// 从 ContactNotifier 的已加载好友列表中查找 peer 的显示名。
  ///
  /// 对单聊会话 [conversationId] 格式为 "private:uid1:uid2"（兼容 "uid1_uid2"），
  /// 提取非当前用户的 uid 并从好友列表中匹配名称。
  /// 未找到时返回 `null`，由 [ConversationModel.displayName] 回退到 conversationId。
  String? _resolvePeerName(String conversationId, int currentUserId) {
    final contact = ref.read(contactNotifierProvider);
    if (contact is! ContactLoaded) return null;

    final peerUid = ConversationIdUtils.extractPeerUid(
      conversationId,
      currentUserId,
    );
    if (peerUid == null) return null;

    for (final friend in contact.friends) {
      if (friend.uid == peerUid) {
        return friend.display;
      }
    }
    return null;
  }

  void _onReadReceipt(dynamic payload, String userId) {
    final convId = payload.conversationId as String?;
    if (convId == null) return;
    final currentState = state;
    if (currentState is! ConvListLoaded) return;

    for (final c in currentState.conversations) {
      if (c.conversationId == convId && c.unreadCount > 0) {
        final dao = ref.read(conversationsDaoProvider);
        dao.upsert(c.copyWith(unreadCount: 0));
        break;
      }
    }
  }

  /// 删除会话（仅删除会话记录，不删好友/不退群）。
  Future<void> deleteConversation(String conversationId) async {
    try {
      final repo = ref.read(conversationRepositoryProvider);
      await repo.delete(conversationId);
      // 同步删除本地缓存 → Stream 自动推 UI
      final dao = ref.read(conversationsDaoProvider);
      await dao.deleteById(conversationId);
    } catch (_) {
      // 远端删除失败不阻塞本地清理
      final dao = ref.read(conversationsDaoProvider);
      await dao.deleteById(conversationId);
    }
  }

  /// 手动刷新（供 UI 下拉刷新/刷新按钮调用）。
  ///
  /// 不设置 Loading 状态——[RefreshIndicator] 自身已有动画反馈。
  /// 写库后由 Stream 推 UI；若数据未变则 Stream 不推、UI 维持当前 Ready 态。
  /// 返回 `true` 表示成功，`false` 表示失败（驱动 [RefreshButton] 动画）。
  Future<bool> refresh() async {
    if (_disposed) return false;
    final userId =
        ref.read(tokenManagerProvider).getCurrentUserId()?.toString() ?? '0';
    return _fetchFromServer(userId, isBackground: false);
  }

  // 供 ReconnectCompensationService 调用
  void onConversationsFetched(ConvListResp resp) {
    final userId =
        ref.read(tokenManagerProvider).getCurrentUserId()?.toString() ?? '0';
    _fetchFromServer(userId, isBackground: true);
  }

  void onCompensationComplete(CompensateState state) {
    final userId =
        ref.read(tokenManagerProvider).getCurrentUserId()?.toString() ?? '0';
    _fetchFromServer(userId, isBackground: true);
  }
}

final conversationListProvider =
    NotifierProvider<ConversationListNotifier, ConversationListState>(
  ConversationListNotifier.new,
);
