import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/widgets/operation_loading.dart';
import '../../../generated/nebula/user/user.pbenum.dart';
import 'settings_repository_provider.dart';

/// 好友申请通过模式 Notifier。
///
/// 启动时从服务端拉取当前值，用户选择后即时更新。
class PrivacyNotifier extends Notifier<FriendApprovalMode> {
  @override
  FriendApprovalMode build() => FriendApprovalMode.WAIT_APPROVAL;

  /// 从服务端加载当前隐私配置。
  Future<void> load() async {
    final repo = ref.read(settingsRepositoryProvider);
    try {
      final resp = await ref.withLoading(
        () => repo.getPrivacy(),
        null, // 后台加载，不显示 loading 文字
      );
      if (resp.hasFriendApproval()) {
        state = resp.friendApproval;
      }
    } catch (_) {
      // 加载失败保留默认值，不影响页面可操作性
    }
  }

  /// 更新好友申请模式。
  Future<void> setMode(FriendApprovalMode mode) async {
    final repo = ref.read(settingsRepositoryProvider);
    await repo.setPrivacy(mode: mode);
    state = mode;
  }
}

/// 好友申请通过模式 Provider。
final privacyNotifierProvider =
    NotifierProvider<PrivacyNotifier, FriendApprovalMode>(PrivacyNotifier.new);
