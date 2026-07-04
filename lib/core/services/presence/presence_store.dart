import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nebula_flutter/core/services/server_clock.dart';

/// 在场状态值约定(Phase 7 S 任务)。
///
/// 与 `StatusChangedPayload.status` 字段(int32)对齐:
/// - 0 = ONLINE(在线)
/// - 1 = OFFLINE(离线)
/// - 2 = HIDDEN(隐身/对本人隐藏)
/// - 其他 = 未知(显示为 OFFLINE)
///
/// 注:后端 proto 当前未提供 PresenceStatus 枚举,这里用 const 兜底。
/// 后续后端加 enum 后,改为读取 enum 即可,本文件不动调用方。
class PresenceStatus {
  static const int online = 0;
  static const int offline = 1;
  static const int hidden = 2;

  static String label(int status) {
    switch (status) {
      case 0:
        return '在线';
      case 1:
        return '离线';
      case 2:
        return '隐身';
      default:
        return '未知';
    }
  }
}

/// 单个 uid 的在场状态。
class PresenceState {
  final int uid;
  final int status;
  final int lastUpdateMs;

  const PresenceState({
    required this.uid,
    required this.status,
    required this.lastUpdateMs,
  });

  bool get isOnline => status == PresenceStatus.online;
  bool get isHidden => status == PresenceStatus.hidden;
}

/// 全局在场状态存储(Phase 7 S 任务)。
///
/// **设计动机**:
/// - 服务端通过 `STATUS_CHANGED` push 推送 uid 在线状态变更
/// - UI 端需要在多个页面展示:好友列表头像角标 / 群成员头像 / 聊天页头部
/// - 集中存储避免每个 UI 各自 listen push
///
/// **生命周期**:
/// - 内存存储(不持久化):用户退出 app 后,所有 uid 状态被丢弃
/// - 重新登录后等待服务端首次 `STATUS_CHANGED` push 重建
///
/// **过期策略**:
/// - 状态附 `lastUpdateMs` 时间戳,UI 可据此判断"是否已 stale"
/// - 不主动清理过期项(uid 列表可能很大,清理逻辑需权衡)
///   - 简单策略:不清理(uid 长期在线/离线都可接受,内存代价 = uid 数 × ~16B)
///
/// **数据流**:
/// ```
/// STATUS_CHANGED push → PresenceStore.update(uid, status) → Stream 推送
///                                                           ↓
///                                                  UI 订阅 watch(uid)
/// ```
class PresenceStore {
  static const int _maxCapacity = 5000;
  static const int _staleThresholdMs = 24 * 60 * 60 * 1000; // 24h

  final Map<int, PresenceState> _states = {};
  final StreamController<PresenceState> _changes = StreamController.broadcast();
  int _updateCount = 0;

  /// 同步获取 uid 当前状态(可能为 null — 从未收到 push)。
  PresenceState? get(int uid) => _states[uid];

  /// 更新 uid 状态(由 push 路径调用)。
  ///
  /// 同时通知所有订阅该 uid 的 UI 重新构建。
  void update(int uid, int status) {
    final state = PresenceState(
      uid: uid,
      status: status,
      lastUpdateMs: serverClock.nowMs(),
    );
    _states[uid] = state;

    // 容量上限：逐出最旧条目
    if (_states.length > _maxCapacity) _evictOldest();

    // 定期清理 > 24h 未更新的 stale 条目
    _updateCount++;
    if (_updateCount % 100 == 0) _evictStale();

    _changes.add(state);
  }

  /// 逐出 lastUpdateMs 最小的条目（LRU 近似）。
  void _evictOldest() {
    int? oldestUid;
    int oldestTime = double.maxFinite.toInt();
    for (final e in _states.entries) {
      if (e.value.lastUpdateMs < oldestTime) {
        oldestTime = e.value.lastUpdateMs;
        oldestUid = e.key;
      }
    }
    if (oldestUid != null) {
      _states.remove(oldestUid);
      _changes.add(PresenceState(uid: oldestUid, status: PresenceStatus.offline, lastUpdateMs: serverClock.nowMs()));
    }
  }

  /// 清理超过 24h 未更新的条目。
  /// 逐出前推送 OFFLINE 状态，避免 UI 残留在线绿点。
  void _evictStale() {
    final now = serverClock.nowMs();
    final toEvict = <int>[];
    for (final e in _states.entries) {
      if (now - e.value.lastUpdateMs > _staleThresholdMs) {
        toEvict.add(e.key);
      }
    }
    for (final uid in toEvict) {
      _states.remove(uid);
      _changes.add(PresenceState(uid: uid, status: PresenceStatus.offline, lastUpdateMs: now));
    }
  }

  /// 订阅单个 uid 的状态变化。
  ///
  /// 返回的 Stream:
  /// - listen 时若 _states[uid] 已有值,**同步**在 multi 回调中 push seed
  /// - 后续每次 update 都发出新状态
  /// - 取消订阅时自动断开
  Stream<PresenceState> watch(int uid) {
    return Stream<PresenceState>.multi((controller) {
      final seed = _states[uid];
      if (seed != null) {
        controller.add(seed);
      }
      final sub = _changes.stream
          .where((s) => s.uid == uid)
          .listen(controller.add, onError: controller.addError);
      controller.onCancel = () => sub.cancel();
    });
  }

  /// 清空所有状态(登出/切换账号时调用)。
  void clear() {
    _states.clear();
  }

  /// 释放资源(Provider dispose 时调用)。
  void dispose() {
    _changes.close();
  }
}

/// PresenceStore Provider(全局单例,keepAlive=true)。
///
/// 整个 app 共享同一份"uid→在线状态"映射,多个 UI 页面订阅不同 uid。
final presenceStoreProvider = Provider<PresenceStore>((ref) {
  final store = PresenceStore();
  ref.onDispose(store.dispose);
  return store;
});
