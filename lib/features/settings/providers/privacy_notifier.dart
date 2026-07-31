import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/generated/nebula/user/user.pbenum.dart';
import 'package:nebula_flutter/features/settings/providers/settings_repository_provider.dart';

/// 好友申请通过模式 Notifier。
///
/// 启动时从服务端拉取当前值，用户选择后即时更新。
class PrivacyNotifier extends Notifier<FriendApprovalMode> {
  @override
  FriendApprovalMode build() => FriendApprovalMode.WAIT_APPROVAL;

  /// 从服务端加载当前隐私配置。
  ///
  /// 这是后台加载，不应激活全局 [LoadingBarrier]（阻塞式、不可手动关闭的遮罩）：
  /// 在弱网/请求挂起时会一直卡在屏幕上无法 dismiss。直接请求即可，结果就绪后更新 state。
  Future<void> load() async {
    final repo = ref.read(settingsRepositoryProvider);
    try {
      final resp = await repo.getPrivacy();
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
