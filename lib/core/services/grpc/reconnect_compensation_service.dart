import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../constants/api_methods.dart';
import '../../constants/auth_status.dart';

import '../../../features/auth/providers/auth_provider.dart'
    show authStatusProvider, tokenManagerProvider;
import '../../../features/chat/data/repositories/message_repository_provider.dart';
import '../../../features/chat/providers/chat_notifier.dart';
import '../../../features/contact/data/repositories/friend_repository_provider.dart';
import '../../../features/contact/providers/contact_notifier.dart';
import '../../../features/conversation/data/repositories/conversation_repository_provider.dart';
import '../../../features/conversation/providers/conversation_list_provider.dart';
import '../../../features/group/providers/group_notifier.dart';
import '../../../generated/nebula/conversation/conversation.pb.dart';
import '../../utils/nebula_logger.dart';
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
/// 内部用 [_isCompensating] 布尔守卫，重连事件触发期间后续事件被丢弃。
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
  bool _isCompensating = false;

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
    if (_isCompensating) {
      _log.warning('补偿流程进行中，跳过本次重连事件 (reconnectedAt=${event.reconnectedAt})');
      return;
    }
    _isCompensating = true;
    try {
      await _runCompensation(event);
    } finally {
      _isCompensating = false;
    }
  }

  Future<void> _runCompensation(ReconnectSuccessEvent event) async {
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

    // 步骤 2: 为每个会话拉消息（仅在步骤 1 成功时有列表可遍历）
    if (convListResp != null) {
      for (final conv in convListResp.conversations) {
        // 校验 conversationId 格式，跳过非法数据
        if (conv.conversationId.isEmpty) {
          _log.warning('步骤 2 跳过空 conversationId');
          continue;
        }
        try {
          await _compensateMessages(conv).timeout(_stepTimeout);
        } catch (e) {
          _log.error('步骤 2 conv=${conv.conversationId} 失败: $e', error: e);
          errors['message/${conv.conversationId}'] = e;
        }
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

  /// 补拉单会话的消息：先查 seq，比对本地 lastSeen 后按 gap 决定是否 pull。
  ///
  /// 补拉策略：服务端 seq 大于本地 lastSeenSeq 时按 gap 拉取。
  ///
  /// 当前 lastSeenSeq 暂统一为 0（Drift 后续会持久化 per-conv seq），
  /// 意味着断连后任何消息都会触发"拉最近 50 条"作为补偿起点。
  Future<void> _compensateMessages(ConversationBrief conv) async {
    final convId = conv.conversationId;
    final messageRepo = _container.read(messageRepositoryProvider);

    final seqResp = await messageRepo.getSeq(convId).timeout(_stepTimeout);
    // ignore: todo
    // TODO: 后续从 Drift 读 per-conversation lastSeenSeq 后替换此硬编码
    final lastSeen = 0;

    // 无 gap：seq<=lastSeen 时直接跳过；初次连接（lastSeen=0 且 seq=0）也走此路径
    if (seqResp.seq.toInt() <= lastSeen) return;

    final pullResp = await messageRepo
        .pull(
          convId,
          cursor: lastSeen,
          limit: 50,
          direction: ApiMethods.pullForward,
        )
        .timeout(_stepTimeout);
    _container
        .read(chatNotifierProvider(convId).notifier)
        .onMessagesPulled(pullResp);
  }

  /// 取消订阅。Riverpod Provider dispose 时由框架自动调用。
  void dispose() {
    _sub?.cancel();
    _sub = null;
    _log.info('断连补偿服务已释放');
  }
}
