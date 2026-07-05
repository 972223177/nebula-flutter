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

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nebula_flutter/core/error/app_exceptions.dart';
import 'package:nebula_flutter/core/services/grpc/cancel_token.dart';
import 'package:nebula_flutter/core/services/local/database_provider.dart';
import 'package:nebula_flutter/core/utils/nebula_logger.dart';
import 'package:nebula_flutter/features/auth/providers/token_service.dart';
import 'package:nebula_flutter/features/conversation/data/models/conversation_model.dart';
import 'package:nebula_flutter/features/conversation/data/repositories/conversation_repository_provider.dart';
import 'package:nebula_flutter/generated/nebula/conversation/conversation.pb.dart';

const _log = NebulaLogger('ConvSyncHandler');

/// 服务端拉取会话列表并写库(初次拉取路径)。
///
/// 返回 `true` 表示成功,`false` 表示失败。
///
/// [onError] 失败时回调(notifier 用此设置 Error state;Reconnect 流程传 null
/// ——失败由 service 自身的 errors map 记录,不污染 state)。
///
/// **注意**:`UnauthorizedException` 时会直接调用 [TokenService.route]
/// 跳转登录页。这是冷启动场景的正确行为(token 无效应跳登录)。手动刷新
/// 应使用 [refreshConversations],避免刷新失败把用户踢出。
Future<bool> fetchAndWriteConversations(
  Ref ref,
  String userId, {
  CancelToken? cancelToken,
  bool isBackground = false,
  void Function(String message)? onError,
}) async {
  try {
    final repo = ref.read(conversationRepositoryProvider);
    final resp =
        await repo.list(cancelToken: cancelToken ?? CancelToken());
    await writeConvListResp(ref, resp, userId);
    return true;
  } on UnauthorizedException {
    TokenService.route(ref);
    onError?.call('未授权，请重新登录');
    return false;
  } catch (e) {
    onError?.call('$e');
    return false;
  }
}

/// 服务端拉取会话列表并写库(手动刷新 / 下拉刷新路径)。
///
/// 与 [fetchAndWriteConversations] 的区别:
///   - `UnauthorizedException` **不**跳登录页,仅通过 [onError] 回调返回错误。
///     手动刷新时 token 意外失效不应把用户踢出当前页面。
///   - 冷启动 / 未登录等场景应使用 [fetchAndWriteConversations]。
///
/// [cancelToken] 可选传入外部管理的令牌。不传时内部创建独立令牌(不可被外部取消)。
Future<bool> refreshConversations(
  Ref ref,
  String userId, {
  CancelToken? cancelToken,
  bool isBackground = false,
  void Function(String message)? onError,
}) async {
  try {
    final repo = ref.read(conversationRepositoryProvider);
    final resp =
        await repo.list(cancelToken: cancelToken ?? CancelToken());
    await writeConvListResp(ref, resp, userId);
    return true;
  } on UnauthorizedException {
    onError?.call('会话已过期，请重新登录');
    return false;
  } catch (e) {
    onError?.call('$e');
    return false;
  }
}

/// 把 `ConvListResp` 写库(Stream 自动推 UI)。
///
/// 保留当前数据库的 unreadCount(由 dao.upsertPreservingUnread 内部处理),
/// 防止服务端拉回时把本地累加的未读清零。
///
/// 复用点:
///   - [fetchAndWriteConversations] 先 RPC 再调此
///   - `ReconnectCompensationService` 步 1 已拉好数据时直接传
Future<void> writeConvListResp(
  Ref ref,
  ConvListResp resp,
  String userId,
) async {
  final dao = ref.read(conversationsDaoProvider);
  final currentUserId = int.parse(userId);
  for (final pb in resp.conversations) {
    final model = ConversationModel.fromProto(pb, userId: currentUserId);
    if (pb.type == 'group') {
      _log.info('从服务端同步群会话: conv=${pb.conversationId}, '
          'protoName="${pb.name}", modelName="${model.name}", '
          'displayName="${model.displayName}"');
    }
    await dao.upsertPreservingUnread(model);
  }
}
