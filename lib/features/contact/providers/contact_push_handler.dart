import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/services/local/database_provider.dart';
import 'package:nebula_flutter/core/services/server_clock.dart';
import 'package:nebula_flutter/core/utils/nebula_logger.dart';
import 'package:nebula_flutter/features/contact/data/models/friend_model.dart';
import 'package:nebula_flutter/generated/nebula/friend/friend.pbenum.dart';
import 'package:nebula_flutter/features/contact/data/repositories/friend_repository_provider.dart';

/// [ContactNotifier] 的 push 事件处理模块。
///
/// 从 [ContactNotifier] 提取以减少主文件行数，遵循 MVN 单向数据流：
/// push → 写库（Drift）→ Stream 自动推 UI，**不直接写 state**。
class ContactPushHandler {
  final Ref _ref;
  final String Function() _getUserId;
  final void Function() _resetSessionRead;
  final NebulaLogger _log;

  ContactPushHandler({
    required this._ref,
    required this._getUserId,
    required this._resetSessionRead,
    required this._log,
  });

  /// 处理 FRIEND_REQUEST push：新建待处理请求行。
  ///
  /// 新推送到达时重置已读标记以点亮红点。
  Future<void> onFriendRequest(dynamic payload, int toUid) async {
    _resetSessionRead();
    final reqsDao = _ref.read(friendRequestsDaoProvider);
    await reqsDao.upsert(
      FriendRequestModel(
        requestId: payload.requestId.toInt(),
        fromUid: payload.fromUid.toInt(),
        toUid: toUid,
        fromUsername: payload.fromUsername,
        fromAvatar: payload.fromAvatar,
        message: payload.message,
        status: FriendRequestStatus.PENDING,
        createdAt: serverClock.nowMs(),
      ),
    );
  }

  /// 确保好友行存在：先查重，再拉资料落库（拉取失败降级占位行）。
  ///
  /// 抽出供 [onFriendAccepted]（FRIEND_ACCEPTED push）与
  /// [ContactNotifier.acceptRequest]（用户主动接受）共用，避免
  /// "已接受但好友列表无此好友"（push 丢失/离线时）的数据丢失。
  Future<void> ensureFriendRow(int uid) async {
    if (uid <= 0) {
      _log.warning('ensureFriendRow 收到无效 uid: $uid');
      return;
    }
    final friendsDao = _ref.read(friendsDaoProvider);
    final userIdStr = _getUserId();
    final existing = await friendsDao.findByUid(userIdStr, uid);
    if (existing != null) return;

    final profile = await _fetchFriendProfile(uid);
    if (profile != null) {
      final createdAt = profile.createdAt.toInt() > 0
          ? profile.createdAt.toInt()
          : serverClock.nowMs();
      await friendsDao.upsert(
        FriendModel(
          uid: uid,
          username: profile.username,
          displayName: profile.displayName,
          avatarUrl: profile.avatarUrl,
          status: 'active',
          createdAt: createdAt,
        ),
        userId: userIdStr,
      );
    } else {
      // 拉取失败降级：占位行保证好友不丢失。
      await friendsDao.upsert(
        FriendModel(
          uid: uid,
          username: '',
          displayName: '',
          avatarUrl: '',
          status: 'active',
          createdAt: serverClock.nowMs(),
        ),
        userId: userIdStr,
      );
    }
  }

  /// 处理 FRIEND_ACCEPTED push：确保好友行落地（资料经 userBatchGet 补全）。
  Future<void> onFriendAccepted(dynamic payload, int toUid) async {
    final uid = payload.uid?.toInt() ?? 0;
    await ensureFriendRow(uid);
  }

  /// 向 user/batchGet 拉取单个好友资料；失败或空结果返回 null。
  Future<dynamic> _fetchFriendProfile(int uid) async {
    try {
      final repo = _ref.read(friendRepositoryProvider);
      final resp = await repo.userBatchGet([uid]);
      return resp.users.isEmpty ? null : resp.users.first;
    } catch (e) {
      _log.debug('拉取好友资料失败(uid=$uid): $e');
      return null;
    }
  }
}
