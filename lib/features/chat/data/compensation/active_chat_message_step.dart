import 'package:nebula_flutter/core/services/active_chat_registry.dart';
import 'package:nebula_flutter/core/services/grpc/compensation/compensation_step.dart';
import 'package:nebula_flutter/core/services/grpc/connection_config.dart';
import 'package:nebula_flutter/core/services/local/database_provider.dart';
import 'package:nebula_flutter/core/utils/nebula_logger.dart';
import 'package:nebula_flutter/generated/nebula/conversation/conversation.pb.dart';
import 'package:nebula_flutter/features/chat/data/models/message_model.dart';
import 'package:nebula_flutter/features/chat/data/repositories/message_repository_provider.dart';

/// 步骤 2：仅对活跃会话补拉消息。
///
/// **消费**：`ctx['convListResp']`（步骤 1 产出）。
///
/// 非活跃会话不在此全量补拉：其「消息概要」已由步骤 1 刷新，
/// 完整历史等用户点进会话时由 `ChatNotifier._syncFromServer` 自行 backward 追平。
class ActiveChatMessageStep implements CompensationStep {
  const ActiveChatMessageStep();

  static final _log = const NebulaLogger('ActiveChatMessageStep');

  @override
  String get name => 'activeChatMessages';

  static const _pullTimeout = Duration(seconds: 8);
  static const _pullLimit = 50;
  static const _maxPullRounds = 20;

  @override
  Future<void> execute(CompensationContext ctx) async {
    final convListResp = ctx.get<ConvListResp>('convListResp');
    if (convListResp == null) return;

    final activeChats = ctx.container.read(activeChatRegistryProvider);
    final toCompensate = convListResp.conversations
        .where((c) =>
            c.conversationId.isNotEmpty && activeChats.contains(c.conversationId))
        .toList();

    _log.info(
      '对 ${toCompensate.length}/${convListResp.conversations.length} '
      '个活跃会话补拉消息，其余依赖概要刷新 + 打开时自补',
    );

    var i = 0;
    while (i < toCompensate.length) {
      final batch = toCompensate.skip(i).take(ConnectionConfig.pullConcurrency);
      final futures = batch.map((conv) async {
        try {
          await _compensateMessages(ctx, conv);
        } catch (e) {
          _log.error('conv=${conv.conversationId} 失败: $e', error: e);
          ctx.errors['message/${conv.conversationId}'] = e;
        }
      });
      await Future.wait(futures);
      i += ConnectionConfig.pullConcurrency;
    }
  }

  /// 补拉单会话的消息：先查本地 max(seq) + 服务端 seq，按 gap 多轮 pull 追平。
  Future<void> _compensateMessages(
    CompensationContext ctx,
    ConversationBrief conv,
  ) async {
    final convId = conv.conversationId;
    final messageRepo = ctx.container.read(messageRepositoryProvider);
    final messagesDao = ctx.container.read(messagesDaoProvider);

    final seqResp = await messageRepo.getSeq(convId).timeout(ConnectionConfig.stepTimeout);
    final serverSeq = seqResp.seq.toInt();

    var cursor = await messagesDao.getMaxMsgId(convId);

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
          )
          .timeout(_pullTimeout);

      if (pullResp.messages.isEmpty) {
        _log.warning(
          'conv=$convId 第 $round 轮 pull 返回空 (cursor=$cursor, server=$serverSeq)',
        );
        break;
      }

      final msgIds = pullResp.messages
          .map((m) => m.msgId.toInt())
          .where((id) => id > 0);
      final existing = await messagesDao.findExistingByMsgIds(convId, msgIds);
      final models = mapPulledMessages(pullResp.messages, existing);
      await messagesDao.upsertBatch(models);

      final newMax = await messagesDao.getMaxMsgId(convId);
      _log.debug(
        'conv=$convId 第 $round 轮拉了 ${pullResp.messages.length} 条, '
        'local $cursor -> $newMax (hasMore=${pullResp.hasMore})',
      );

      if (newMax <= cursor) {
        _log.warning(
          'conv=$convId 第 $round 轮 pull 后本地 max 未增长 '
          '(cursor=$cursor, newMax=$newMax)，停止',
        );
        break;
      }
      cursor = newMax;

      if (!pullResp.hasMore) {
        if (cursor < serverSeq) {
          _log.warning(
            'conv=$convId hasMore=false 但 local=$cursor < server=$serverSeq',
          );
        }
        break;
      }
    }

    if (round >= _maxPullRounds && cursor < serverSeq) {
      _log.warning(
        'conv=$convId 达到 maxPullRounds=$_maxPullRounds '
        '(local=$cursor, server=$serverSeq)，停止',
      );
    }
  }
}
