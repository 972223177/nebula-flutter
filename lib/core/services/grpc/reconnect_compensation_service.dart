import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../constants/api_methods.dart';
import '../../constants/auth_status.dart';

import '../../../features/auth/providers/auth_provider.dart'
    show authStatusProvider, tokenManagerProvider;
import '../../../features/chat/data/models/message_model.dart';
import '../../../features/chat/data/repositories/message_repository_provider.dart';
import '../../../features/contact/data/repositories/friend_repository_provider.dart';
import '../../../features/contact/providers/contact_notifier.dart';
import '../../../features/conversation/data/repositories/conversation_repository_provider.dart';
import '../../../features/conversation/providers/conversation_list_provider.dart';
import '../../../features/group/providers/group_notifier.dart';
import '../../../generated/nebula/conversation/conversation.pb.dart';
import '../../utils/nebula_logger.dart';
import '../local/database_provider.dart';
import '../server_clock.dart';
import 'grpc_isolate_event.dart';

/// 断连补偿流程的状态快照。
///
/// 记录本次补偿的开始时间与每步的失败信息（key 为步骤名）。
/// [errors] 非空不代表补偿失败，只是部分步骤需要下次重连后再次补偿。
class CompensateState {
  /// 补偿流程开始时间。
  final DateTime startedAt;

  /// 步骤 key → 错误对象。
  ///
  /// 步骤 key 格式约定：
  /// - `conversation/list`：会话列表拉取失败
  /// - `message/{conversationId}`：某会话的 seq 查询或消息补拉失败
  /// - `friend/requests` / `friend/list`：好友相关步骤失败
  /// - `group/{conversationId}/members`：某群成员拉取失败
  final Map<String, Object> errors;

  const CompensateState({required this.startedAt, this.errors = const {}});

  /// 复制并替换 [errors]。
  CompensateState copyWith({Map<String, Object>? errors}) =>
      CompensateState(startedAt: startedAt, errors: errors ?? this.errors);

  /// 是否存在任何步骤失败。
  bool get hasErrors => errors.isNotEmpty;
}

/// CONN-06 断连补偿服务（5 步同步）。
///
/// 在 gRPC 重连成功后由 [GrpcEngine.onReconnectSuccess] 触发，
/// 串行执行 5 步补拉流程并把结果通过 Notifier 公开方法下发到 UI / Drift：
///
/// 1. 拉取会话列表 → `ConversationListNotifier.onConversationsFetched`
/// 2. 对每个会话：查 seq + 按 gap 拉消息 → `ChatNotifier.onMessagesPulled`
/// 3. 拉取好友请求 + 好友列表 → `ContactNotifier.onFriendsRefreshed`
/// 4. 对每个群会话：拉群成员 → `GroupNotifier.onMembersUpdated`
/// 5. 收尾通知 → `ConversationListNotifier.onCompensationComplete`
///
/// ## 并发去重
/// 内部用 [_compensating] Completer 守卫，重连事件触发期间后续事件被丢弃，
/// dispose 时 complete 取消进行中的补偿。
///
/// ## 错误处理
/// 每步独立 try/catch，错误累计到 [CompensateState.errors]，
/// 不中断后续步骤，保证断连后最大程度恢复 UI 状态。
///
/// ## 步骤超时
/// 每个步骤有独立超时保护（[_stepTimeout]），避免某步 hang 导致整个补偿卡死。
///
/// ## Web 平台
/// [start] 内部检查 [kIsWeb]，Web 平台 gRPC 不可用，直接 return。
class ReconnectCompensationService {
  static final _log = NebulaLogger('ReconnectCompensationService');

  /// 每个补偿步骤的硬超时（避免某步 hang 阻塞整个补偿流程）。
  static const Duration _stepTimeout = Duration(seconds: 15);

  /// 单轮 pull 超时（小于 _stepTimeout，避免单轮慢斩首整个会话补偿）。
  static const Duration _pullTimeout = Duration(seconds: 8);

  /// 步骤 2 消息补拉并发数（HTTP/2 多路复用，5 路安全）。
  static const int _pullConcurrency = 5;

  /// 注入 [ProviderContainer] 与重连事件流。
  ///
  /// [_container] 由调用方提供，便于测试时注入 mock Repository override；
  /// 生产环境下应传入 `ProviderContainer`（如 `app_init.dart` 持有）。
  /// [_onReconnectSuccess] 同理，便于测试时注入可控流；
  /// 生产环境下应传入 `engine.onReconnectSuccess`。
  ///
  /// 注：使用 [ProviderContainer] 而非 [Ref]，因为本服务只读不订阅，
  /// 用 [ProviderContainer.read] 已足够，且方便测试直接构造。
  ReconnectCompensationService(this._container, this._onReconnectSuccess);

  final ProviderContainer _container;
  final Stream<ReconnectSuccessEvent> _onReconnectSuccess;

  /// 守卫：补偿流程进行中再次触发的事件被丢弃。
  /// 使用 Completer 替代 bool，便于 dispose 时主动取消进行中的补偿。
  Completer<void>? _compensating;

  /// 重连事件订阅。
  StreamSubscription<ReconnectSuccessEvent>? _sub;

  /// 启动订阅。建议在 [AppInit] 中、gRPC 连接建立后调用一次。
  void start() {
    if (kIsWeb) {
      _log.info('Web 平台跳过断连补偿服务（gRPC 不可用）');
      return;
    }
    if (_sub != null) {
      _log.warning('start() 已调用过，跳过重复订阅');
      return;
    }
    _log.info('订阅 grpcEngine.onReconnectSuccess 启动断连补偿...');
    _sub = _onReconnectSuccess.listen(_onReconnect);
  }

  Future<void> _onReconnect(ReconnectSuccessEvent event) async {
    if (_compensating != null) {
      _log.warning('补偿流程进行中，跳过本次重连事件 (reconnectedAt=${event.reconnectedAt})');
      return;
    }
    _compensating = Completer<void>();
    try {
      await _runCompensation(event);
    } finally {
      _compensating?.complete();
      _compensating = null;
    }
  }

  Future<void> _runCompensation(ReconnectSuccessEvent event) async {
    // dispose() 已取消，早退避免操作已失效的 container
    if (_compensating?.isCompleted ?? false) return;

    // 以 authStatusProvider 为鉴权唯一真相源，避免 token 过期但缓存 userId 残留的竞态
    final authStatus = _container.read(authStatusProvider);
    if (authStatus != AuthStatus.authenticated) {
      _log.info('跳过断连补偿（鉴权状态=$authStatus，非 authenticated）');
      return;
    }

    final userId =
        _container.read(tokenManagerProvider).getCurrentUserId()?.toString();

    _log.info(
      '开始执行断连补偿 5 步流程 (userId=$userId, reconnectedAt=${event.reconnectedAt})',
    );
    final state = CompensateState(startedAt: serverClock.now());
    final errors = <String, Object>{};

    // 步骤 1: 拉取会话列表
    ConvListResp? convListResp;
    try {
      final convRepo = _container.read(conversationRepositoryProvider);
      convListResp =
          await convRepo.list().timeout(_stepTimeout);
      _container
          .read(conversationListProvider.notifier)
          .onConversationsFetched(convListResp);
    } catch (e) {
      _log.error('步骤 1 conversation/list 失败: $e', error: e);
      errors[ApiMethods.conversationList] = e;
    }

    // 步骤 2: 并发补拉全量会话的消息（HTTP/2 多路复用，5 个一批）
    if (convListResp != null) {
      final toCompensate = convListResp.conversations
          .where((c) => c.conversationId.isNotEmpty)
          .toList();

      var i = 0;
      while (i < toCompensate.length) {
        final batch = toCompensate.skip(i).take(_pullConcurrency);
        final futures = batch.map((conv) async {
          try {
            await _compensateMessages(conv).timeout(_stepTimeout);
          } catch (e) {
            _log.error('步骤 2 conv=${conv.conversationId} 失败: $e', error: e);
            errors['message/${conv.conversationId}'] = e;
          }
        });
        await Future.wait(futures);
        i += _pullConcurrency;
      }
    }

    // 步骤 3: 好友
    try {
      final friendRepo = _container.read(friendRepositoryProvider);
      final reqs = await friendRepo.requests().timeout(_stepTimeout);
      final list = await friendRepo.list().timeout(_stepTimeout);
      _container
          .read(contactNotifierProvider.notifier)
          .onFriendsRefreshed(reqs, list);
    } catch (e) {
      _log.error('步骤 3 friend 失败: $e', error: e);
      errors['friend'] = e;
    }

    // 步骤 4: 群成员（仅缓存中已有群；新群等下一轮）
    if (convListResp != null) {
      for (final conv in convListResp.conversations) {
        // 校验群聊类型
        if (conv.type != 'group' || conv.conversationId.isEmpty) continue;
        try {
          final convRepo = _container.read(conversationRepositoryProvider);
          final members = await convRepo
              .groupMembers(conv.conversationId)
              .timeout(_stepTimeout);
          _container
              .read(groupNotifierProvider.notifier)
              .onMembersUpdated(conv.conversationId, members);
        } catch (e) {
          _log.error('步骤 4 group=${conv.conversationId} 失败: $e', error: e);
          errors['group/${conv.conversationId}/members'] = e;
        }
      }
    }

    // 步骤 5: 收尾通知
    _container
        .read(conversationListProvider.notifier)
        .onCompensationComplete(state.copyWith(errors: errors));

    if (errors.isEmpty) {
      _log.info('断连补偿 5 步流程全部完成');
    } else {
      _log.warning(
        '断连补偿 5 步流程完成，存在 ${errors.length} 个失败步骤: ${errors.keys.toList()}',
      );
    }
  }

  /// 补拉单会话的消息：先查本地 max(seq) + 服务端 seq，按 gap 多轮 pull 追平。
  ///
  /// ## 补拉策略
  ///
  /// 起点 cursor = 本地 `messages` 表的 `max(seq where conversationId=X)`。
  /// 终点 = 服务端 `getSeq` 返回的 serverSeq。
  ///
  /// 多轮循环:每轮 `pull(cursor, limit=50, direction=forward)`,拿到一批后
  /// 写库(自动更新本地 max),用新的 max 作下轮 cursor。直到 max >= serverSeq
  /// 或 hasMore=false。
  ///
  /// ## 与旧实现的差异
  ///
  /// 旧实现硬编码 `lastSeen=0`,意味着断连期间产生的消息**只能拉到最近 50 条**,
  /// 中间消息**永久丢失**。新实现从本地 max 起步,确保追上 serverSeq。
  ///
  /// ## 兜底
  ///
  /// `hasMore=false` 但 max < serverSeq 时记 warning 并停止(服务端协议层
  /// 应不会出现这种情况;若出现表明 cursor 协议设计有缺陷,需查 backend)。
  ///
  /// 单次循环上限 [_maxPullRounds] 防失控(防止分页协议 bug 死循环)。
  Future<void> _compensateMessages(ConversationBrief conv) async {
    final convId = conv.conversationId;
    final messageRepo = _container.read(messageRepositoryProvider);
    final messagesDao = _container.read(messagesDaoProvider);

    // 查 serverSeq
    final seqResp = await messageRepo.getSeq(convId).timeout(_stepTimeout);
    final serverSeq = seqResp.seq.toInt();

    // 起点:本地 max(msgId)。表空时为 0。
    var cursor = await messagesDao.getMaxMsgId(convId);

    // 无 gap:本地已追上
    if (cursor >= serverSeq) {
      _log.debug('conv=$convId 无 gap (local=$cursor, server=$serverSeq)');
      return;
    }

    _log.info(
      'conv=$convId 补偿消息: gap=${serverSeq - cursor}, server=$serverSeq, '
      '本地=$cursor, 开始多轮 pull',
    );

    var round = 0;
    while (cursor < serverSeq && round < _maxPullRounds) {
      round++;
      final pullResp = await messageRepo
          .pull(
            convId,
            cursor: cursor,
            limit: _pullLimit,
            direction: ApiMethods.pullForward,
          )
          .timeout(_pullTimeout);

      if (pullResp.messages.isEmpty) {
        _log.warning(
          'conv=$convId 第 $round 轮 pull 返回空,停止 (cursor=$cursor, server=$serverSeq)',
        );
        break;
      }

      // 直接写库(绕开 chatNotifier):SSOT 原则,补偿数据应直接入 Drift,
      // 不触发 chatNotifier build(否则会再调 _syncFromServer 拉一次 backward,
      // 与本次 forward 重复)。Stream 推 UI 自然反映。
      await messagesDao.upsertBatch(
        pullResp.messages
            .map((m) => MessageModel.fromProto(m, status: MessageStatus.sent))
            .toList(),
      );

      // 用最新 max(msgId) 作下一轮 cursor
      final newMax = await messagesDao.getMaxMsgId(convId);
      _log.debug(
        'conv=$convId 第 $round 轮拉了 ${pullResp.messages.length} 条, '
        'local $cursor -> $newMax (hasMore=${pullResp.hasMore})',
      );

      if (newMax <= cursor) {
        // 写库后 max 没增长 → 服务端在 cursor 处有断点,继续拉也拉不到。
        // 这种情况需 backend 修;此处只能停止。
        _log.warning(
          'conv=$convId 第 $round 轮 pull 后本地 max 未增长 '
          '(cursor=$cursor, newMax=$newMax),可能服务端 cursor 协议有 gap,停止',
        );
        break;
      }
      cursor = newMax;

      if (!pullResp.hasMore) {
        // 服务端说没更多了,即使 cursor < serverSeq 也只能接受
        if (cursor < serverSeq) {
          _log.warning(
            'conv=$convId hasMore=false 但 local=$cursor < server=$serverSeq,'
            '可能服务端数据被截断',
          );
        }
        break;
      }
    }

    if (round >= _maxPullRounds && cursor < serverSeq) {
      _log.warning(
        'conv=$convId 达到 maxPullRounds=$_maxPullRounds 仍未追平 '
        '(local=$cursor, server=$serverSeq),停止',
      );
    }
  }

  static const int _pullLimit = 50;

  /// 多轮 pull 上限,防分页协议 bug 死循环。
  /// 20 轮 × 50 条 = 1000 条,正常断连足够；超限等用户点进会话后 ChatNotifier 独立补。
  static const int _maxPullRounds = 20;

  /// 取消订阅并中止进行中的补偿流程。
  /// Riverpod Provider dispose 时由框架自动调用。
  void dispose() {
    _sub?.cancel();
    _sub = null;
    _compensating?.complete(); // 取消进行中的补偿（_runCompensation 检 isCompleted 早退）
    _compensating = null;
    _log.info('断连补偿服务已释放');
  }
}
