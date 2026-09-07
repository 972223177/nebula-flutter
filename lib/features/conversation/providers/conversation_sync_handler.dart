/// 会话列表的服务端拉取 + 写库(单一职责)。
///
/// 拆出此 handler 的动机:
///   - 原 `ConversationListNotifier` 混了"拉数据" / "订阅 stream" / "处理 push" / "用户操作"
///     四类职责,300+ 行难读难测
///   - 此模块只负责 "拉数据 → 写库",不持有 state、不订阅 stream
///   - 复用:初次拉取 / 手动刷新 / Reconnect 补偿 走同一份写库逻辑
///
/// Stream 推 UI 由 `ConversationListNotifier` 的 `dao.watchAll` 订阅负责,
/// 本模块**不感知** state。
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nebula_flutter/core/error/app_exceptions.dart';
import 'package:nebula_flutter/core/services/grpc/cancel_token.dart';
import 'package:nebula_flutter/core/services/local/database_provider.dart';
import 'package:nebula_flutter/core/services/user_info_service.dart';
import 'package:nebula_flutter/core/utils/nebula_logger.dart';
import 'package:nebula_flutter/features/conversation/data/conversation_id_utils.dart';
import 'package:nebula_flutter/core/models/conversation_model.dart';
import 'package:nebula_flutter/features/conversation/data/repositories/conversation_repository_provider.dart';
import 'package:nebula_flutter/generated/nebula/conversation/conversation.pb.dart';

const _log = NebulaLogger('ConvSyncHandler');

/// 服务端拉取会话列表并写库(初次拉取 / 手动刷新 / 重连补偿 共用单一入口)。
///
/// 返回 [ConvListResp](成功)或 `null`(失败,由 [onError] 上报)。
///
/// [onError] 由各调用方自行决定语义:首屏填 `ConvListError`、重连补偿记
/// `errors` map。授权失效(1001/110x)已由 GrpcCodec 唯一入口统一处理
/// (自动刷新 token,刷新失败才登出),此处仅经 [onError] 给出友好文案。
///
/// ## 并发去重(inflight 守卫)
/// module 级 [_convListInFlight] 保证「首屏进入会话列表」与「重连补偿步骤 1」
/// 几乎同时触发时,只发 **1 次** `repo.list()`,两调用方共享同一响应。
/// 写库([writeConvListResp])与单聊资料刷新([_refreshPeerInfos])均在守卫内
/// 执行一次(幂等);错误上报由各自 [onError] 负责,成功路径不触发、失败路径
/// 各自触发,互不干扰。
Future<ConvListResp?> fetchConversations(
  Ref ref,
  String userId, {
  CancelToken? cancelToken,
  void Function(String message)? onError,
}) async {
  try {
    return await _guardedFetchConvList(ref, userId, cancelToken ?? CancelToken());
  } on UnauthorizedException {
    onError?.call('未授权，请重新登录');
    return null;
  } catch (e) {
    onError?.call('$e');
    return null;
  }
}

/// 带 inflight 守卫的底层拉取:仅去重 `repo.list()` 这一网络请求。
///
/// 并发调用时后者直接复用前者的 [Future],两者共享同一响应;写库与单聊资料
/// 刷新在守卫内执行一次,避免重复 RPC 与重复写库。
Future<ConvListResp>? _convListInFlight;

Future<ConvListResp> _guardedFetchConvList(
  Ref ref,
  String userId,
  CancelToken token,
) {
  if (_convListInFlight != null) return _convListInFlight!;
  final completer = Completer<ConvListResp>();
  _convListInFlight = completer.future;
  (() async {
    try {
      final repo = ref.read(conversationRepositoryProvider);
      final resp = await repo.list(cancelToken: token);
      await writeConvListResp(ref, resp, userId);
      // 后台批量刷新单聊对方资料(N2),不阻塞列表同步主流程与调用方等待
      unawaited(_refreshPeerInfos(ref, resp, userId));
      completer.complete(resp);
    } catch (e, st) {
      completer.completeError(e, st);
    } finally {
      _convListInFlight = null;
    }
  })();
  return completer.future;
}

/// 批量刷新单聊对方资料(N2):一次 [UserInfoService.resolveAll] 覆盖全部 miss 的
/// peer,消除"每条会话各发一次单条 userBatchGet"的问题。网络失败仅告警忽略,
/// 不阻断列表同步主流程。
Future<void> _refreshPeerInfos(Ref ref, ConvListResp resp, String userId) async {
  final currentUserId = int.tryParse(userId) ?? 0;
  final peers = <int>{};
  for (final pb in resp.conversations) {
    if (pb.type != ConversationType.PRIVATE) continue;
    final peer =
        ConversationIdUtils.extractPeerUid(pb.conversationId, currentUserId);
    if (peer != null) peers.add(peer);
  }
  if (peers.isEmpty) return;
  try {
    await ref.read(userInfoServiceProvider).resolveAll(peers.toList());
  } catch (e) {
    _log.warning('批量刷新单聊对方资料失败(忽略): $e');
  }
}

/// 把 `ConvListResp` 写库(Stream 自动推 UI)。
///
/// 保留当前数据库的 unreadCount(由 dao 内部处理)，防止服务端拉回时把本地
/// 累加的未读清零。批量走**单事务**（[ConversationsDao.upsertAllPreservingUnread]）：
/// N 条会话从 N 次独立写事务收敛为 1 次提交，conversations 表级失效与
/// watchAll 重发从 N 次收敛为 1 次（启动链路分析 P0-1′）。
///
/// 复用点：
///   - [fetchConversations] 先 RPC 再调此(并发时经 inflight 守卫只执行一次)
///   - `ReconnectCompensationService` 步 1 经 `ConversationListNotifier.fetchAndWrite`
///     已拉好数据时由 [fetchConversations] 统一写库
Future<void> writeConvListResp(
  Ref ref,
  ConvListResp resp,
  String userId,
) async {
  final dao = ref.read(conversationsDaoProvider);
  final currentUserId = int.tryParse(userId) ?? 0;
  final models = <ConversationModel>[];
  for (final pb in resp.conversations) {
    final model = ConversationModel.fromProto(pb, userId: currentUserId);
    if (pb.type == ConversationType.GROUP) {
      _log.info('从服务端同步群会话: conv=${pb.conversationId}, '
          'protoName="${pb.name}", modelName="${model.name}", '
          'displayName="${model.displayName}"');
    }
    models.add(model);
  }
  await dao.upsertAllPreservingUnread(models);
}
