import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/services/grpc/cancel_scope.dart';
import 'package:nebula_flutter/core/services/server_clock.dart';
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart';
import 'package:nebula_flutter/generated/nebula/friend/friend.pb.dart';
import 'package:nebula_flutter/features/contact/data/models/friend_model.dart';
import 'package:nebula_flutter/features/contact/data/repositories/friend_repository_provider.dart';
import 'package:nebula_flutter/features/contact/providers/contact_notifier.dart';

// ==========================================================================
// 好友申请页状态
// ==========================================================================

sealed class FriendRequestPageState {
  const FriendRequestPageState();
}

class FriendRequestPageLoading extends FriendRequestPageState {
  const FriendRequestPageLoading();
}

class FriendRequestPageLoadError extends FriendRequestPageState {
  final String message;
  const FriendRequestPageLoadError(this.message);
}

class FriendRequestPageReady extends FriendRequestPageState {
  final List<FriendRequestModel> requests;
  final Set<int> acceptingIds;
  final Set<int> rejectingIds;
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
// 二级全屏页独立管理状态，不共享一级页的 contactNotifierProvider。
// 进入时拉取 → 操作时直接更新自身状态 → 离开自动销毁。
class FriendRequestNotifier extends Notifier<FriendRequestPageState> with CancelScope<FriendRequestPageState> {
  final _acceptingIds = <int>{};
  final _rejectingIds = <int>{};
  String? _errorMessage;

  @override
  FriendRequestPageState scopedBuild() {
    Future.microtask(() => _load());
    return const FriendRequestPageLoading();
  }

  /// 刷新 / 首次加载。
  /// 返回 `true` 表示成功，`false` 表示失败。
  Future<bool> refresh() => _load();

  Future<bool> _load() async {
    try {
      // 进入页面即标记已读，清除红点
      ref.read(contactNotifierProvider.notifier).markRequestsRead();
      final repo = ref.read(friendRepositoryProvider);
      final resp = await repo.requests(
        cancelToken: cancelToken,
        direction: FriendRequestDirection.INCOMING,
      );
      final currentUserId = ref.read(tokenManagerProvider).getCurrentUserId() ?? 0;
      final requests = resp.requests.map((r) => FriendRequestModel(
            requestId: r.requestId.toInt(),
            fromUid: r.fromUid.toInt(),
            toUid: currentUserId,
            fromUsername: r.fromUsername,
            fromAvatar: r.fromAvatar,
            message: r.message,
            status: r.status,
            createdAt: serverClock.nowMs(),
          )).toList();
      state = FriendRequestPageReady(
        requests: requests,
        acceptingIds: _acceptingIds,
        rejectingIds: _rejectingIds,
      );
      return true;
    } catch (e) {
      state = FriendRequestPageLoadError('$e');
      return false;
    }
  }

  // ─── 用户操作 ───

  Future<void> accept(int requestId) => withCancel((token) async {
    _addAccepting(requestId);
    try {
      await ref.read(contactNotifierProvider.notifier).acceptRequest(requestId, cancelToken: token);
      // 成功后清错误：防止上一次失败残留
      _errorMessage = null;
      _removeFromLocal(requestId);
    } catch (e) {
      _patchReady(errorMessage: '接受好友申请失败: $e');
    } finally {
      _removeAccepting(requestId);
    }
  });

  Future<void> reject(int requestId) => withCancel((token) async {
    _addRejecting(requestId);
    try {
      await ref.read(contactNotifierProvider.notifier).rejectRequest(requestId, cancelToken: token);
      // 成功后清错误：防止上一次失败残留
      _errorMessage = null;
      _removeFromLocal(requestId);
    } catch (e) {
      _patchReady(errorMessage: '拒绝好友申请失败: $e');
    } finally {
      _removeRejecting(requestId);
    }
  });

  void clearError() => _patchReady(clearError: true);

  // ─── 内部 ───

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

  void _removeFromLocal(int requestId) {
    final current = state;
    if (current is! FriendRequestPageReady) return;
    state = FriendRequestPageReady(
      requests: current.requests.where((r) => r.requestId != requestId).toList(),
      acceptingIds: _acceptingIds,
      rejectingIds: _rejectingIds,
    );
  }

  void _patchReady({String? errorMessage, bool clearError = false}) {
    _errorMessage = clearError ? null : errorMessage;
    _emit();
  }

  bool _isReady() => state is FriendRequestPageReady;

  void _emit() {
    final current = state;
    if (current is! FriendRequestPageReady) return;
    state = FriendRequestPageReady(
      requests: current.requests,
      acceptingIds: _acceptingIds,
      rejectingIds: _rejectingIds,
      errorMessage: _errorMessage,
    );
  }
}

final friendRequestViewModelProvider =
    NotifierProvider.autoDispose<FriendRequestNotifier, FriendRequestPageState>(
  FriendRequestNotifier.new,
);
