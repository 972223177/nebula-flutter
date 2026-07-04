/// 会话列表的用户操作(单一职责)。
///
/// 拆出此 handler 的动机:
///   - 原 `ConversationListNotifier` 混了"用户操作"(删除/刷新)与"状态管理"
///   - 用户操作涉及"RPC + 本地同步"两步,且失败时需降级处理
///
/// 当前 ops:
///   - `deleteConversation`: 删除会话(本地 + 远端,远端失败不阻塞本地清理)
///
/// 不持有 state,通过 [Ref] 读 dao / repo。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nebula_flutter/core/services/local/database_provider.dart';
import 'package:nebula_flutter/core/utils/nebula_logger.dart';
import 'package:nebula_flutter/features/conversation/data/repositories/conversation_repository_provider.dart';

const _log = NebulaLogger('ConversationOpsHandler');

/// 删除会话(仅删除记录,不删好友/不退群)。
///
/// 先调远端 delete(失败也不阻塞),再删本地缓存(Stream 自动推 UI)。
/// 远端失败时仍清本地:用户视角"会话消失"是更可预期的行为。
Future<void> deleteConversation(Ref ref, String conversationId) async {
  final dao = ref.read(conversationsDaoProvider);
  try {
    final repo = ref.read(conversationRepositoryProvider);
    await repo.delete(conversationId);
  } catch (e) {
    _log.debug('远端删除会话失败: $e');
  }
  await dao.deleteById(conversationId);
}
