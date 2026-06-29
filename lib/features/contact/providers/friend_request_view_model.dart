import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'contact_notifier.dart';

// ==========================================================================
// 好友申请页状态（页面级，不污染全局 ContactState）
// ==========================================================================

sealed class FriendRequestPageState {
  const FriendRequestPageState();
}

/// 无操作中。
class FriendRequestPageIdle extends FriendRequestPageState {
  const FriendRequestPageIdle();
}

/// 进入页面首次拉取中（页面顶部不显示 loading，不影响列表）。
class FriendRequestPageRefreshing extends FriendRequestPageState {
  const FriendRequestPageRefreshing();
}

/// 接受某条请求中（用于禁用对应行的按钮）。
class FriendRequestPageAccepting extends FriendRequestPageState {
  final int requestId;
  const FriendRequestPageAccepting(this.requestId);
}

/// 拒绝某条请求中。
class FriendRequestPageRejecting extends FriendRequestPageState {
  final int requestId;
  const FriendRequestPageRejecting(this.requestId);
}

/// 操作失败（页面通过 ref.listen 弹 SnackBar，下次动作自动覆盖）。
class FriendRequestPageError extends FriendRequestPageState {
  final String message;
  final int? requestId;
  const FriendRequestPageError(this.message, {this.requestId});
}

// ==========================================================================
// FriendRequestNotifier — ViewModel
// ==========================================================================
//
// 业务职责：
// 1. refresh() — 进入页面主动拉取最新好友申请
// 2. accept/reject — 委派给 ContactNotifier.acceptRequest/rejectRequest
// 3. markRead — 委派给 ContactNotifier.markRequestsRead
//
// 状态管理：
// - 数据列表本身由 ContactNotifier 通过 Drift Stream 推送（SSOT 不变）
// - ViewModel 只持有"操作态"（Accepting/Rejecting/Error），不持有业务数据
// - View 通过 ref.watch(contactNotifierProvider) 拿数据，
//   ref.watch(friendRequestViewModelProvider) 拿操作态
//
// 销毁语义：autoDispose，离开页面自动清理 _disposed 守卫。
class FriendRequestNotifier extends Notifier<FriendRequestPageState> {
  @override
  FriendRequestPageState build() => const FriendRequestPageIdle();

  /// 进入页面主动拉取最新好友申请。
  ///
  /// - 委派给 ContactNotifier.refreshRequests()（走 Drift upsert + Stream）
  /// - 失败仅打日志（页面有缓存兜底，不污染 Error 态）
  /// - 拉取期间设 Refreshing 态（仅用于日志/调试，不阻断列表）
  Future<void> refresh() async {
    state = const FriendRequestPageRefreshing();
    try {
      await ref.read(contactNotifierProvider.notifier).refreshRequests();
      state = const FriendRequestPageIdle();
    } catch (e) {
      // 拉取失败：保留缓存，仅记日志（页面层用 Stream 数据兜底）
      state = const FriendRequestPageIdle();
    }
  }

  /// 接受好友申请。
  ///
  /// - 委派给 ContactNotifier.acceptRequest（写库 + 服务端调用）
  /// - 失败：state = Error(message)，页面 ref.listen 弹 SnackBar
  Future<void> accept(int requestId) async {
    state = FriendRequestPageAccepting(requestId);
    try {
      await ref.read(contactNotifierProvider.notifier).acceptRequest(requestId);
      state = const FriendRequestPageIdle();
    } catch (e) {
      state = FriendRequestPageError('接受好友申请失败: $e', requestId: requestId);
    }
  }

  /// 拒绝好友申请。
  Future<void> reject(int requestId) async {
    state = FriendRequestPageRejecting(requestId);
    try {
      await ref.read(contactNotifierProvider.notifier).rejectRequest(requestId);
      state = const FriendRequestPageIdle();
    } catch (e) {
      state = FriendRequestPageError('拒绝好友申请失败: $e', requestId: requestId);
    }
  }

  /// 标记好友申请为已读（清红点）。
  void markRead() {
    ref.read(contactNotifierProvider.notifier).markRequestsRead();
  }
}

final friendRequestViewModelProvider =
    NotifierProvider.autoDispose<FriendRequestNotifier, FriendRequestPageState>(
  FriendRequestNotifier.new,
);
