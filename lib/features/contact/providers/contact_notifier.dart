import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/services/grpc/reconnect_compensation_service.dart';
import '../../../../core/utils/nebula_logger.dart';
import '../../../../generated/nebula/friend/friend.pb.dart';

/// 联系人状态占位（CONN-06 断连补偿阶段最小契约）。
///
/// 完整 Proto → Domain Model 转换、Hive 缓存写入与好友请求红点逻辑
/// 留待 Phase 2 由 Contact 页面消费时实现。
class ContactState {
  const ContactState();
}

/// 联系人 Notifier（Riverpod 3.x）。
///
/// 当前阶段仅作为 [ReconnectCompensationService] 调用的目标：
/// - [onFriendsRefreshed] 接收好友申请 + 好友列表
///
/// 内部状态更新、Proto → Domain Model 转换、Hive 写入留待 Phase 2。
class ContactNotifier extends Notifier<ContactState> {
  static final _log = NebulaLogger('ContactNotifier');

  @override
  ContactState build() => const ContactState();

  /// [ReconnectCompensationService] 调用：步骤 3 完成后写入内存 + Hive。
  void onFriendsRefreshed(FriendRequestsResp requests, FriendListResp friends) {
    _log.debug(
      'onFriendsRefreshed, requests=${requests.requests.length}, '
      'friends=${friends.friends.length}',
    );
  }
}

/// [ContactNotifier] 的 Provider 入口。
final contactNotifierProvider = NotifierProvider<ContactNotifier, ContactState>(
  ContactNotifier.new,
);
