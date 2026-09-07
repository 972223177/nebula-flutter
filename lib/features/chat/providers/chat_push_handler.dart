import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nebula_flutter/core/models/message_model.dart';
import 'package:nebula_flutter/core/services/local/daos/messages_dao.dart';
import 'package:nebula_flutter/core/services/local/database_provider.dart';
import 'package:nebula_flutter/generated/nebula/message/message.pb.dart';

/// ACK / READ 状态更新的微批合并窗口。
///
/// 帧率分析报告 C-2：批量推送（对端一次性读回 N 条 / 重连补偿回放）逐条
/// upsert 会触发 N 次 messages 表写 → N 次 Drift Stream 重发 → N 轮
/// distinctContent 比对 + UI 列表重建。150ms 窗口内合并同一消息的多次状态
/// 流转（后到覆盖先到：read > delivered），窗口结束一次 [MessagesDao.upsertBatch]
/// 落库——N 次写库收敛为 1 次。150ms 对状态图标（单勾→双勾）无感知。
const Duration kAckFlushWindow = Duration(milliseconds: 150);

/// 单条待落库的状态更新（消息快照 + 目标状态）。
class _PendingStatusUpdate {
  final MessageModel model;
  final MessageStatus status;

  const _PendingStatusUpdate(this.model, this.status);
}

/// Push 事件处理辅助类。
///
/// 从 [ChatNotifier] 拆分出 deliverAck / readReceipt / messagesPulled
/// 等 push 事件的写库逻辑，减少 notifier 文件大小。
class ChatPushHandler {
  final String conversationId;
  final Ref _ref;
  final List<int> pendingAcks;

  /// 回调：将批量拉到的消息写入 DB 并更新 hasMore。
  void Function(PullMessagesResp) writeMessagesToDb = (_) {};

  /// C-2 微批合并器：localId → 待落库更新（同消息后到覆盖先到）。
  final Map<String, _PendingStatusUpdate> _pendingStatusUpdates = {};

  /// 合并窗口 Timer（null = 无在途窗口；已在跑则不重设，避免无限顺延）。
  Timer? _statusFlushTimer;

  /// DAO 缓存：[disposeFlush] 在 notifier `ref.onDispose` 中调用时 ref.read
  /// 非法（容器可能已释放），故首次使用时缓存实例。数据库为 app 生命周期
  /// 单例，缓存安全。
  MessagesDao? _cachedDao;
  MessagesDao get _dao {
    final cached = _cachedDao;
    if (cached != null) return cached;
    final dao = _ref.read(messagesDaoProvider);
    _cachedDao = dao;
    return dao;
  }

  ChatPushHandler({
    required this.conversationId,
    required this._ref,
    List<int>? pendingAcks,
  }) : pendingAcks = pendingAcks ?? [];

  /// 接收 DELIVERY_ACK push 事件。
  ///
  /// [isLoaded] 为 false 时缓存 msgId 到 [pendingAcks]，
  /// 等待 state 就绪后通过 [flushPendingAcks] 回放。
  Future<void> onDeliveryAck(
    dynamic ack,
    dynamic state, {
    bool isLoaded = true,
  }) async {
    if (ack.conversationId != conversationId) return;
    final msgId = ack.msgId.toInt();
    if (!isLoaded) {
      pendingAcks.add(msgId);
      return;
    }
    // Check for ChatLoaded via duck-typing (avoids circular import)
    if (state.runtimeType.toString() != 'ChatLoaded') return;
    final messages = state.messages as List<MessageModel>;
    _enqueueStatusUpdate(msgId, messages, MessageStatus.delivered);
  }

  /// 接收 READ_RECEIPT push 事件。
  Future<void> onReadReceipt(
    dynamic receipt,
    List<MessageModel> messages,
  ) async {
    if (receipt.conversationId != conversationId) return;
    if (messages.isEmpty) return;
    _enqueueStatusUpdate(receipt.msgId.toInt(), messages, MessageStatus.read);
  }

  /// C-2：状态更新入微批合并器（不直接写库）。
  ///
  /// 在 [messages] 中按 msgId 找到目标消息后登记到 [_pendingStatusUpdates]，
  /// 由 [_scheduleStatusFlush] 的窗口统一落库。
  void _enqueueStatusUpdate(
    int msgId,
    List<MessageModel> messages,
    MessageStatus status,
  ) {
    for (final m in messages) {
      if (m.msgId == msgId) {
        _pendingStatusUpdates[m.localId] = _PendingStatusUpdate(m, status);
        break;
      }
    }
    _scheduleStatusFlush();
  }

  /// 开启（或延续）合并窗口：窗口结束统一 flush。已在跑则不重设。
  void _scheduleStatusFlush() {
    _statusFlushTimer ??= Timer(kAckFlushWindow, () {
      _flushStatusUpdates();
    });
  }

  /// 合并器 flush：一次 [MessagesDao.upsertBatch] 落库（Drift batch 单事务
  /// → 单次 Stream 重发）。
  ///
  /// 注意：upsert 使用**捕获时的消息快照**。若窗口内该消息内容被并发改写
  /// （如 seq 回写），会被快照覆盖——概率极低，且该消息的下一次 Stream 事件
  /// 会以最新内容再推一轮，自愈。
  Future<void> _flushStatusUpdates() async {
    _statusFlushTimer = null;
    if (_pendingStatusUpdates.isEmpty) return;
    final updates = _pendingStatusUpdates.values
        .map((u) => u.model.copyWith(status: u.status))
        .toList(growable: false);
    _pendingStatusUpdates.clear();
    await _dao.upsertBatch(updates);
  }

  /// 立即 flush 合并器（供 [ChatNotifier] `ref.onDispose` 调用）。
  ///
  /// 取消在途窗口 Timer 并把已登记的状态更新立刻批量落库，避免离开会话时
  /// 窗口内的 ACK/READ 更新丢失（状态图标停留在旧状态且无后续事件自愈）。
  Future<void> disposeFlush() {
    _statusFlushTimer?.cancel();
    _statusFlushTimer = null;
    return _flushStatusUpdates();
  }

  /// 回放缓存的 DELIVERY_ACK（state 首次变为 ChatLoaded 时调用）。
  ///
  /// C-2：msgId Set 化匹配（消双重循环）+ 匹配项一次 [MessagesDao.upsertBatch]
  /// 落库——原实现逐条 upsert，N 条 pending = N 次写库 + N 次 Stream 重发。
  void flushPendingAcks(List<MessageModel> messages) {
    if (pendingAcks.isEmpty) return;
    final pending = pendingAcks.toSet();
    pendingAcks.clear();
    final updates = <MessageModel>[];
    for (final m in messages) {
      if (m.msgId != null && pending.contains(m.msgId)) {
        updates.add(m.copyWith(status: MessageStatus.delivered));
      }
    }
    if (updates.isEmpty) return;
    _dao.upsertBatch(updates);
  }

  /// 供 ReconnectCompensationService 调用：数据已拉好，仅写库。
  void onMessagesPulled(PullMessagesResp resp) {
    writeMessagesToDb(resp);
  }
}
