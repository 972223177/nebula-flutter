import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/services/grpc/reconnect_compensation_service.dart';
import '../../../../core/utils/nebula_logger.dart';
import '../../../../generated/nebula/message/message.pb.dart';

/// 单会话消息状态占位（CONN-06 断连补偿阶段最小契约）。
///
/// [conversationId] 作为 family key 区分不同会话。
/// 完整 Proto → Domain Model 转换、Hive 缓存写入、消息分页与去重逻辑
/// 留待 Phase 2 由 Chat 页面消费时实现。
class ChatState {
  final String conversationId;

  const ChatState({required this.conversationId});
}

/// 单会话消息 Notifier（Riverpod 3.x family by conversationId）。
///
/// 当前阶段仅作为 [ReconnectCompensationService] 调用的目标：
/// - [onMessagesPulled] 接收补拉的消息
///
/// 内部状态更新、Proto → Domain Model 转换、Hive 写入留待 Phase 2。
///
/// ## Riverpod 3.x 适配
/// 3.x 移除了 `FamilyNotifier`，改用普通 [Notifier] + 构造注入 arg。
class ChatNotifier extends Notifier<ChatState> {
  static final _log = NebulaLogger('ChatNotifier');

  /// Riverpod 3.x family 通过构造注入 arg（见 [NotifierProvider.family]）。
  ChatNotifier(this.conversationId);

  final String conversationId;

  @override
  ChatState build() => ChatState(conversationId: conversationId);

  /// [ReconnectCompensationService] 调用：步骤 2 补拉完成。
  void onMessagesPulled(PullMessagesResp resp) {
    _log.debug(
      'onMessagesPulled convId=$conversationId, count=${resp.messages.length}',
    );
  }
}

/// [ChatNotifier] 的 Provider 入口（family by conversationId）。
final chatNotifierProvider =
    NotifierProvider.family<ChatNotifier, ChatState, String>(ChatNotifier.new);
