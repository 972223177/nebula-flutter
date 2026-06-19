import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/services/grpc/reconnect_compensation_service.dart';
import '../../../../core/utils/nebula_logger.dart';
import '../../../../generated/nebula/conversation/conversation.pb.dart';

/// 会话列表状态占位（CONN-06 断连补偿阶段最小契约）。
///
/// 完整 Proto → Domain Model 转换、Hive 缓存写入与未读计数逻辑
/// 留待 Phase 2 由 ConversationList 页面消费时实现。
class ConversationListState {
  const ConversationListState();
}

/// 会话列表 Notifier（Riverpod 3.x）。
///
/// 当前阶段仅作为 [ReconnectCompensationService] 调用的目标：
/// - [onConversationsFetched] 接收拉取的会话列表
/// - [onCompensationComplete] 接收补偿流程收尾通知
///
/// 内部状态更新、Proto → Domain Model 转换、Hive 写入留待 Phase 2。
class ConversationListNotifier extends Notifier<ConversationListState> {
  static final _log = NebulaLogger('ConversationListNotifier');

  @override
  ConversationListState build() => const ConversationListState();

  /// [ReconnectCompensationService] 调用：步骤 1 完成后写入内存 + Hive。
  void onConversationsFetched(ConvListResp resp) {
    _log.debug('onConversationsFetched, items=${resp.conversations.length}');
  }

  /// [ReconnectCompensationService] 调用：补偿流程结束。
  void onCompensationComplete(CompensateState state) {
    _log.debug('onCompensationComplete, errors=${state.errors.length}');
  }
}

/// [ConversationListNotifier] 的 Provider 入口。
final conversationListProvider =
    NotifierProvider<ConversationListNotifier, ConversationListState>(
      ConversationListNotifier.new,
    );
