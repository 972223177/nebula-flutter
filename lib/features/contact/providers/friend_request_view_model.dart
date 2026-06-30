import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/models/friend_model.dart';
import 'contact_notifier.dart';

// ==========================================================================
// 好友申请页状态（组合:数据 + 操作态,Widget 零业务判断）
// ==========================================================================
//
// sealed class 表达:
// - FriendRequestPageLoading — 首次拉取中
// - FriendRequestPageLoadError — 拉取失败且无缓存
// - FriendRequestPageReady — 加载完成,含数据 + 操作态 + 一次性错误
sealed class FriendRequestPageState {
  const FriendRequestPageState();
}

/// 首次加载中（页面显示 loading）。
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

  /// 给定 requestId 是否正在 accept 中（按钮变灰、icon 变色）。
  bool isAccepting(int requestId) => acceptingIds.contains(requestId);

  /// 给定 requestId 是否正在 reject 中。
  bool isRejecting(int requestId) => rejectingIds.contains(requestId);

  /// 给定 requestId 是否处于任意操作中（按钮 disabled 用）。
  bool isOperating(int requestId) =>
      acceptingIds.contains(requestId) || rejectingIds.contains(requestId);

  FriendRequestPageReady copyWith({
    List<FriendRequestModel>? requests,
    Set<int>? acceptingIds,
    Set<int>? rejectingIds,
    String? errorMessage,
    bool clearError = false,
  }) {
    return FriendRequestPageReady(
      requests: requests ?? this.requests,
      acceptingIds: acceptingIds ?? this.acceptingIds,
      rejectingIds: rejectingIds ?? this.rejectingIds,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

// ==========================================================================
// FriendRequestNotifier — ViewModel（autoDispose）
// ==========================================================================
//
// 业务职责：
// 1. build() — 内部 watch ContactNotifier 拿数据 + microtask 拉取 + listen 首次 markRead
// 2. accept/reject — 委派给 ContactNotifier.acceptRequest/rejectRequest
//
// 状态管理：
// - 数据来源：ref.watch(contactNotifierProvider)（Drift Stream 推）
// - 操作态：acceptingId / rejectingId（mutate internal + state = ...）
// - 副作用：errorMessage 通过 FriendRequestPageReady.errorMessage 暴露
//
// 销毁语义：autoDispose，离开页面自动清理。
class FriendRequestNotifier extends Notifier<FriendRequestPageState> {
  @override
  FriendRequestPageState build() {
    // 内部订阅 ContactNotifier,Widget 不再直接 watch 全局
    final contact = ref.watch(contactNotifierProvider);

    // 首次进入 ContactLoaded → 标记已读（清红点）
    ref.listen<ContactState>(contactNotifierProvider, (prev, next) {
      if (prev is! ContactLoaded && next is ContactLoaded) {
        ref.read(contactNotifierProvider.notifier).markRequestsRead();
      }
    });

    // 转换 ContactState → FriendRequestPageState
    // 保留当前操作态(若有),避免 Stream 推送时丢失"按钮置灰"状态
    final current = state;
    if (contact is ContactLoaded) {
      return FriendRequestPageReady(
        requests: contact.incomingRequests,
        acceptingIds: current is FriendRequestPageReady ? current.acceptingIds : const {},
        rejectingIds: current is FriendRequestPageReady ? current.rejectingIds : const {},
        errorMessage: current is FriendRequestPageReady ? current.errorMessage : null,
      );
    }
    if (contact is ContactError) return FriendRequestPageLoadError(contact.message);
    return const FriendRequestPageLoading();
  }

  // ─── 用户操作 ───

  /// 接受好友申请。
  ///
  /// 流程：add acceptingIds → 委派 → 失败设 errorMessage → remove acceptingIds。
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

  // ─── 集合操作助手 ───

  void _addAccepting(int id) {
    final current = state;
    if (current is! FriendRequestPageReady) return;
    state = current.copyWith(
      acceptingIds: {...current.acceptingIds, id},
      clearError: true,
    );
  }

  void _removeAccepting(int id) {
    final current = state;
    if (current is! FriendRequestPageReady) return;
    state = current.copyWith(
      acceptingIds: current.acceptingIds.where((e) => e != id).toSet(),
    );
  }

  void _addRejecting(int id) {
    final current = state;
    if (current is! FriendRequestPageReady) return;
    state = current.copyWith(
      rejectingIds: {...current.rejectingIds, id},
      clearError: true,
    );
  }

  void _removeRejecting(int id) {
    final current = state;
    if (current is! FriendRequestPageReady) return;
    state = current.copyWith(
      rejectingIds: current.rejectingIds.where((e) => e != id).toSet(),
    );
  }

  void _patchReady({
    String? errorMessage,
    bool clearError = false,
  }) {
    final current = state;
    if (current is! FriendRequestPageReady) return;
    state = current.copyWith(
      errorMessage: errorMessage,
      clearError: clearError,
    );
  }
}

final friendRequestViewModelProvider =
    NotifierProvider.autoDispose<FriendRequestNotifier, FriendRequestPageState>(
  FriendRequestNotifier.new,
);
