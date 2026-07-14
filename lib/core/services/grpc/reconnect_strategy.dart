import 'dart:async';

import '../../utils/nebula_logger.dart';

/// 重连策略 — 退避、宽限期、限流统一管理。
///
/// ## 所有计数器集中于此，杜绝"忘了重置 X"类 bug
///
/// | 计数器 | 作用 | reset() | onConnected() |
/// |--------|------|:---:|:---:|
/// | [_retryCount] | 退避延迟 `1<<n`（max 30s） | ✅→0 | wasRetrying→0 |
/// | [_timestamps] | 每小时最多 10 次限流 | ✅→clear | wasRetrying→clear |
/// | [_consecutiveFailures] | 连续 10 次 fatal | ✅→0 | wasRetrying→0 |
///
/// ## 退避表
///
/// | 次数 | 延迟 |
/// |------|------|
/// | 0（首次/用户触发） | 1s |
/// | 1 | 2s |
/// | 2 | 4s |
/// | 3 | 8s |
/// | 4 | 16s |
/// | 5+ | 30s |
class ReconnectStrategy {
  static final _log = const NebulaLogger('ReconnectStrategy');

  // ── 重连计数器 ──

  int _retryCount = 0;
  final _timestamps = <DateTime>[];
  int _consecutiveFailures = 0;

  // ── 宽限期 ──

  Timer? _graceTimer;
  bool _inGrace = false;

  // ── 常量 ──

  static const _maxRetriesPerHour = 10;
  static const _fatalThreshold = 10;
  static const _graceDuration = Duration(seconds: 5);

  // ════════════════════════════════════════════════════════════════
  // 公共 API
  // ════════════════════════════════════════════════════════════════

  /// 当前是否被限流/熔断阻止重连。
  bool get isBlocked {
    final now = DateTime.now();
    _timestamps.removeWhere((ts) => now.difference(ts).inMinutes >= 60);
    return _timestamps.length >= _maxRetriesPerHour ||
        _consecutiveFailures >= _fatalThreshold;
  }

  /// 是否曾进行过重连（_retryCount > 0）。
  /// 用于引擎判断当前 connected 事件是不是重连恢复。
  bool get wasRetrying => _retryCount > 0;

  /// 日志用的摘要信息。
  String get detail => 'retry=$_retryCount, consecutive=$_consecutiveFailures, '
      'hourly=${_timestamps.length}, inGrace=$_inGrace';

  // ════════════════════════════════════════════════════════════════
  // 用户主动操作：完整重置
  // ════════════════════════════════════════════════════════════════

  /// 用户触发的完整重置（send/forceReconnect）。
  ///
  /// 清空所有计数器 + 取消宽限期，下一次重连从 1s 最小延迟开始。
  void reset() {
    cancelGrace();
    _retryCount = 0;
    _timestamps.clear();
    _consecutiveFailures = 0;
    _log.info('策略已重置（用户主动操作）');
  }

  // ════════════════════════════════════════════════════════════════
  // 自动重连调度
  // ════════════════════════════════════════════════════════════════

  /// 计算下一次重连延迟（秒）。
  ///
  /// 返回 -1 表示当前被阻止（每小时限流或连续失败 fatal），不应重连。
  /// 返回 >=0 表示延迟秒数。
  int scheduleDelay() {
    if (isBlocked) {
      if (_timestamps.length >= _maxRetriesPerHour) {
        _log.error('已达每小时最多重连次数（$_maxRetriesPerHour），停止调度');
      }
      if (_consecutiveFailures >= _fatalThreshold) {
        _log.error(
          '连续重连失败 $_consecutiveFailures 次（阈值=$_fatalThreshold），停止自动重连',
        );
      }
      return -1;
    }

    final delay = (1 << _retryCount).clamp(1, 30);
    _log.info(
      '调度重连: 第 ${_retryCount + 1} 次, 延迟 ${delay}s, $detail',
    );
    return delay;
  }

  /// 重连尝试开始时调用（timer 回调），递增失败计数器。
  void onAttempt() {
    _retryCount++;
    _timestamps.add(DateTime.now());
    _consecutiveFailures++;
    _log.info('发起第 $_retryCount 次重连');
  }

  /// 连接成功时调用。
  ///
  /// 仅在 wasRetrying（_retryCount > 0）时清零计数器，
  /// 避免首次连接误清零（现在由 connect/reset 显式控制）。
  void onConnected() {
    if (_retryCount > 0) {
      _log.info('重连成功，清零重试计数 (was=$_retryCount)');
      _retryCount = 0;
      _timestamps.clear();
      _consecutiveFailures = 0;
    } else {
      _log.info('首次连接成功（不重置重试计数）');
    }
    cancelGrace();
  }

  // ════════════════════════════════════════════════════════════════
  // 宽限期
  // ════════════════════════════════════════════════════════════════

  /// 宽限期内不自动重连，到期后调用 [onExpired]。
  ///
  /// 若已在宽限期内则返回 `true`（调用方应直接调度重连），
  /// 否则启动宽限期并返回 `false`。
  bool startGrace(void Function() onExpired) {
    if (_inGrace) {
      _log.info('已在宽限期内 → 直接调度重连');
      return true;
    }
    _inGrace = true;
    _log.info('启动 ${_graceDuration.inSeconds}s 宽限期');
    _graceTimer = Timer(_graceDuration, () {
      _inGrace = false;
      _log.info('宽限期到期');
      onExpired();
    });
    return false;
  }

  void cancelGrace() {
    _graceTimer?.cancel();
    _graceTimer = null;
    _inGrace = false;
  }
}
