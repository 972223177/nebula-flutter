import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/services/local/database_provider.dart';
import '../../../../core/services/server_clock.dart';
import '../../../../core/utils/nebula_logger.dart';
import '../data/models/friend_model.dart';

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
    required Ref ref,
    required String Function() getUserId,
    required void Function() resetSessionRead,
    required NebulaLogger log,
  })  : _ref = ref,
        _getUserId = getUserId,
        _resetSessionRead = resetSessionRead,
        _log = log;

  /// 处理 FRIEND_REQUEST push：新建待处理请求行。
  ///
  /// 新推送到达时重置已读标记以点亮红点。
  Future<void> onFriendRequest(dynamic payload, int toUid) async {
    _resetSessionRead();
    final reqsDao = _ref.read(friendRequestsDaoProvider);
    await reqsDao.upsert(FriendRequestModel(
      requestId: payload.requestId.toInt(),
      fromUid: payload.fromUid.toInt(),
      toUid: toUid,
      fromUsername: payload.fromUsername,
      fromAvatar: payload.fromAvatar,
      message: payload.message,
      status: 'PENDING',
      createdAt: serverClock.nowMs(),
    ));
  }

  /// 处理 FRIEND_ACCEPTED push：仅写对方为新好友行（username/displayName 为空，
  /// 由下次拉取或好友信息同步补全），不触发全量重拉。
  Future<void> onFriendAccepted(dynamic payload, int toUid) async {
    final friendsDao = _ref.read(friendsDaoProvider);
    final uid = payload.uid?.toInt() ?? 0;
    if (uid <= 0) {
      _log.warning('onFriendAccepted 收到无效 uid: $payload');
      return;
    }
    final existing = await friendsDao.findByUid(_getUserId(), uid);
    if (existing != null) return;
    await friendsDao.upsert(
      FriendModel(
        uid: uid,
        username: '',
        displayName: '',
        avatarUrl: '',
        status: 'active',
        createdAt: serverClock.nowMs(),
      ),
      userId: _getUserId(),
    );
  }
}
