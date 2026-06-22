import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nebula_flutter/core/constants/auth_status.dart';
import 'package:nebula_flutter/core/services/grpc/reconnect_compensation_service.dart';
import 'package:nebula_flutter/core/services/local/hive_service.dart';
import 'package:nebula_flutter/core/services/push/push_event_dispatcher.dart';
import 'package:nebula_flutter/core/utils/nebula_logger.dart';
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart';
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
// Notifier
// ==========================================================================

class ConversationListNotifier extends Notifier<ConversationListState> {
  static final _log = NebulaLogger('ConversationListNotifier');
  final List<StreamSubscription> _subscriptions = [];
  bool _disposed = false;

  @override
  ConversationListState build() {
    // 监听鉴权状态——切换用户/登录后触发 rebuild 重新加载数据
    final authStatus = ref.watch(authStatusProvider);
    _disposed = false;

    // 未登录：跳过数据加载，返回空列表
    if (authStatus != AuthStatus.authenticated) {
      ref.onDispose(() {
        _disposed = true;
        for (final sub in _subscriptions) {
          sub.cancel();
        }
        _subscriptions.clear();
      });
      return const ConvListLoaded(conversations: []);
    }

    final dispatcher = ref.read(pushEventDispatcherProvider);

    _subscriptions.add(dispatcher.onChatMessage.listen(_onChatMessage));
    _subscriptions.add(dispatcher.onReadReceipt.listen(_onReadReceipt));

    ref.onDispose(() {
      _disposed = true;
      for (final sub in _subscriptions) {
        sub.cancel();
      }
      _subscriptions.clear();
    });

    _loadFromCache();
    Future.microtask(() => _fetchFromServer(isBackground: false));

    return const ConvListLoading();
  }

  String get _userId =>
      ref.read(tokenManagerProvider).getCurrentUserId()?.toString() ?? '0';

  String get _boxName => 'conv_list_$_userId';

  void _loadFromCache() async {
    try {
      final hive = ref.read(hiveServiceProvider);
      final box = await hive.registerBox<Map<String, dynamic>>(_boxName);
      final convs = box.values
          .map((json) => ConversationModel.fromJson(json as Map<String, dynamic>))
          .toList();
      _sortConversations(convs);
      if (_disposed) return;
      if (state is! ConvListLoading) return; // 网络请求已先返回，不覆盖
      state = ConvListLoaded(conversations: convs);
    } catch (e) {
      _log.warning('加载会话缓存失败: $e');
      // 缓存失败不阻塞 UI，设空列表状态让 _fetchFromServer 网络请求接管
      // 但仅当服务器也未返回时才设空（避免覆盖已成功的网络结果）
      if (!_disposed && state is ConvListLoading) {
        state = const ConvListLoaded(conversations: []);
      }
    }
  }

  Future<void> _fetchFromServer({bool isBackground = false}) async {
    try {
      final repo = ref.read(conversationRepositoryProvider);
      final resp = await repo.list();

      // 保存缓存中的未读计数用于合并
      final currentState = state;
      final Map<String, int> cachedUnread = {};
      if (currentState is ConvListLoaded) {
        for (final c in currentState.conversations) {
          if (c.unreadCount > 0) cachedUnread[c.conversationId] = c.unreadCount;
        }
      }

      final hive = ref.read(hiveServiceProvider);
      final box = await hive.registerBox<Map<String, dynamic>>(_boxName);
      final Map<String, ConversationModel> mergedMap = {};

      for (final pb in resp.conversations) {
        final conv = ConversationModel(
          conversationId: pb.conversationId,
          type: pb.type,
          name: pb.name.isEmpty ? null : pb.name,
          avatarUrl: pb.avatarUrl.isEmpty ? null : pb.avatarUrl,
          lastMessagePreview:
              pb.lastMessagePreview.isEmpty ? null : pb.lastMessagePreview,
          lastMessageTs: pb.lastMessageTs.toInt(),
          lastUpdatedAt: pb.lastUpdatedAt.toInt(),
          unreadCount: cachedUnread[pb.conversationId] ?? 0,
          lastReadMsgId: pb.lastReadMsgId.toInt(),
        );
        mergedMap[conv.conversationId] = conv;
        await box.put(conv.conversationId, conv.toJson());
      }

      final convs = mergedMap.values.toList();
      _sortConversations(convs);
      if (_disposed) return;
      state = ConvListLoaded(conversations: convs);
    } catch (e) {
      if (isBackground) return; // 后台刷新静默失败
      if (_disposed) return;
      state = ConvListError(message: '$e');
    }
  }

  void _onChatMessage(ChatMessage msg) {
    final current = state;
    if (current is! ConvListLoaded) return;

    final existing = current.conversations
        .where((c) => c.conversationId == msg.conversationId)
        .toList();

    final updated = <ConversationModel>[...current.conversations];

    if (existing.isNotEmpty) {
      final idx = updated.indexOf(existing.first);
      updated[idx] = existing.first.copyWith(
        lastMessagePreview: msg.content,
        lastMessageTs: msg.serverTs.toInt(),
        unreadCount: existing.first.unreadCount + 1,
      );
    } else {
      updated.add(ConversationModel(
        conversationId: msg.conversationId,
        type: 'single',
        name: msg.conversationId,
        lastMessagePreview: msg.content,
        lastMessageTs: msg.serverTs.toInt(),
        lastUpdatedAt: msg.serverTs.toInt(),
        unreadCount: 1,
      ));
    }

    _sortConversations(updated);
    state = ConvListLoaded(conversations: updated);
    _saveToHive(updated);
  }

  void _onReadReceipt(dynamic payload) {
    final current = state;
    if (current is! ConvListLoaded) return;
    final convId = payload.conversationId as String?;
    if (convId == null) return;

    final updated = <ConversationModel>[...current.conversations];
    for (var i = 0; i < updated.length; i++) {
      if (updated[i].conversationId == convId && updated[i].unreadCount > 0) {
        updated[i] = updated[i].copyWith(unreadCount: 0);
        break;
      }
    }
    state = ConvListLoaded(conversations: updated);
    _saveToHive(updated);
  }

  void _sortConversations(List<ConversationModel> list) {
    list.sort((a, b) {
      if (a.unreadCount > 0 && b.unreadCount == 0) return -1;
      if (a.unreadCount == 0 && b.unreadCount > 0) return 1;
      return b.lastUpdatedAt.compareTo(a.lastUpdatedAt);
    });
  }

  void _saveToHive(List<ConversationModel> convs) async {
    try {
      final hive = ref.read(hiveServiceProvider);
      final box = await hive.registerBox<Map<String, dynamic>>(_boxName);
      for (final conv in convs) {
        await box.put(conv.conversationId, conv.toJson());
      }
    } catch (e) {
      _log.warning('保存会话缓存失败: $e');
    }
  }

  /// 手动刷新（供 UI 重试按钮调用）。
  Future<void> refresh() async {
    if (_disposed) return;
    state = const ConvListLoading();
    await _fetchFromServer(isBackground: false);
  }

  void onConversationsFetched(ConvListResp resp) =>
      _fetchFromServer(isBackground: true);
  void onCompensationComplete(CompensateState state) =>
      _fetchFromServer(isBackground: true);
}

final conversationListProvider =
    NotifierProvider<ConversationListNotifier, ConversationListState>(
  ConversationListNotifier.new,
);
