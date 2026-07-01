import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/models/friend_model.dart';
import 'contact_notifier.dart';

// ==========================================================================
// 好友申请页状态（组合:数据 + 操作态,Widget 零业务判断）
// ==========================================================================

sealed class FriendRequestPageState {
  const FriendRequestPageState();
}

/// 首次加载中（页面显示骨架屏）。
class FriendRequestPageLoading extends FriendRequestPageState {
  const FriendRequestPageLoading();
}

/// 全局错误（拉取失败且无缓存）。
class FriendRequestPageLoadError extends FriendRequestPageState {
  final String message;
  const FriendRequestPageLoadError(this.message);
}

/// 加载完成 — 含数据 + 当前操作态 + 一次性错误副作用。
class FriendRequestPageReady extends FriendRequestPageState {
  /// 好友申请列表（来自 ContactNotifier.incomingRequests）。
  final List<FriendRequestModel> requests;

  /// 当前正在进行 accept 的 requestId 集合（对应行按钮置灰）。
  ///
  /// 用 Set 而非单变量：支持并发点击多行，add/remove 操作互不干扰。
  final Set<int> acceptingIds;

  /// 当前正在进行 reject 的 requestId 集合（对应行按钮置灰）。
  final Set<int> rejectingIds;

  /// 一次性错误消息（Widget ref.listen 消费后置 null）。
  final String? errorMessage;

  const FriendRequestPageReady({
    required this.requests,
    this.acceptingIds = const {},
    this.rejectingIds = const {},
    this.errorMessage,
  });

  bool isAccepting(int requestId) => acceptingIds.contains(requestId);
  bool isRejecting(int requestId) => rejectingIds.contains(requestId);
  bool isOperating(int requestId) =>
      acceptingIds.contains(requestId) || rejectingIds.contains(requestId);
}

// ==========================================================================
// FriendRequestNotifier — ViewModel（autoDispose）
// ==========================================================================
//
// 操作态（acceptingIds/rejectingIds/errorMessage）用实例字段保存，
// build() 中直接读取字段而非 `state`，避免首次 build 时 self-read 导致的循环依赖。
// Stream 推送时 build() 重入，自动从字段中取出当前操作态透传给 Ready。
class FriendRequestNotifier extends Notifier<FriendRequestPageState> {
  final _acceptingIds = <int>{};
  final _rejectingIds = <int>{};
  String? _errorMessage;

  bool _refreshed = false;

  @override
  FriendRequestPageState build() {
    final contact = ref.watch(contactNotifierProvider);

    ref.listen<ContactState>(contactNotifierProvider, (prev, next) {
      if (prev is! ContactLoaded && next is ContactLoaded) {
        ref.read(contactNotifierProvider.notifier).markRequestsRead();
      }
    });

    // 二级全屏页：每次进入强制刷新，不依赖全局缓存
    if (!_refreshed) {
      _refreshed = true;
      Future.microtask(() => ref.read(contactNotifierProvider.notifier).refreshRequests());
    }

    if (contact is ContactLoaded) {
      return FriendRequestPageReady(
        requests: contact.incomingRequests,
        acceptingIds: _acceptingIds,
        rejectingIds: _rejectingIds,
        errorMessage: _errorMessage,
      );
    }
    if (contact is ContactError) return FriendRequestPageLoadError(contact.message);
    return const FriendRequestPageLoading();
  }

  // ─── 用户操作 ───

  /// 下拉刷新好友申请列表。
  Future<void> refresh() async {
    await ref.read(contactNotifierProvider.notifier).refreshRequests();
  }

  /// 接受好友申请。
  ///
  /// add acceptingIds → 委派 ContactNotifier → 失败设 errorMessage → remove acceptingIds。
  /// 并发安全：add/remove 互不覆盖，Stream 推送不会丢失其他行的操作态。
  Future<void> accept(int requestId) async {
    _addAccepting(requestId);
    try {
      await ref.read(contactNotifierProvider.notifier).acceptRequest(requestId);
    } catch (e) {
      _patchReady(errorMessage: '接受好友申请失败: $e');
    } finally {
      _removeAccepting(requestId);
    }
  }

  /// 拒绝好友申请。
  Future<void> reject(int requestId) async {
    _addRejecting(requestId);
    try {
      await ref.read(contactNotifierProvider.notifier).rejectRequest(requestId);
    } catch (e) {
      _patchReady(errorMessage: '拒绝好友申请失败: $e');
    } finally {
      _removeRejecting(requestId);
    }
  }

  /// 消费一次性错误（Widget ref.listen 调用后清空,避免重复弹 SnackBar）。
  void clearError() {
    _patchReady(clearError: true);
  }

  // ─── 内部：更新实例字段 + 触发 rebuild ───

  void _addAccepting(int id) {
    if (!_isReady()) return;
    _acceptingIds.add(id);
    _errorMessage = null;
    _emit();
  }

  void _removeAccepting(int id) {
    _acceptingIds.remove(id);
    _emit();
  }

  void _addRejecting(int id) {
    if (!_isReady()) return;
    _rejectingIds.add(id);
    _errorMessage = null;
    _emit();
  }

  void _removeRejecting(int id) {
    _rejectingIds.remove(id);
    _emit();
  }

  void _patchReady({String? errorMessage, bool clearError = false}) {
    _errorMessage = clearError ? null : errorMessage;
    _emit();
  }

  bool _isReady() => state is FriendRequestPageReady;

  /// 从全局 Notifier 读取当前数据 + 实例字段，合成新的 Ready state。
  void _emit() {
    final contact = ref.read(contactNotifierProvider);
    if (contact is ContactLoaded) {
      state = FriendRequestPageReady(
        requests: contact.incomingRequests,
        acceptingIds: _acceptingIds,
        rejectingIds: _rejectingIds,
        errorMessage: _errorMessage,
      );
    }
  }
}

final friendRequestViewModelProvider =
    NotifierProvider.autoDispose<FriendRequestNotifier, FriendRequestPageState>(
  FriendRequestNotifier.new,
);
