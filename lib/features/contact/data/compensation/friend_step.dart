import '../../../../core/services/grpc/compensation/compensation_step.dart';
import '../../../../core/services/grpc/connection_config.dart';
import '../../../../generated/nebula/friend/friend.pb.dart';
import '../../data/repositories/friend_repository_provider.dart';
import '../../providers/contact_notifier.dart';

/// 步骤 3：拉取好友请求 + 好友列表。
///
/// 拉取后通过 `ContactNotifier.onFriendsRefreshed` 下发到 UI / Drift。
class FriendStep implements CompensationStep {
  const FriendStep();

  @override
  String get name => 'friend';

  @override
  Future<void> execute(CompensationContext ctx) async {
    final friendRepo = ctx.container.read(friendRepositoryProvider);
    final reqs = await friendRepo
        .requests(direction: FriendRequestDirection.INCOMING)
        .timeout(ConnectionConfig.stepTimeout);
    final list = await friendRepo.list().timeout(ConnectionConfig.stepTimeout);
    ctx.container
        .read(contactNotifierProvider.notifier)
        .onFriendsRefreshed(reqs, list);
  }
}
