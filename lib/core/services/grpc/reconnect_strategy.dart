import 'dart:async';
import 'dart:math';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';

import 'package:nebula_flutter/core/utils/nebula_logger.dart';
import 'package:nebula_flutter/core/services/grpc/connection_config.dart';

/// 重连策略 - 退避、抖动、网络监听、宽限期、限流统一管理。
///
/// ## 所有计数器集中于此，杜绝"忘了重置 X"类 bug
///
/// | 计数器 | 作用 | reset() | onConnected() |
/// |--------|------|:---:|:---:|
/// | [_retryCount] | 退避延迟 `1<<n`（max 30s） | ✅->0 | wasRetrying->0 |
/// | [_timestamps] | 每小时最多 10 次限流 | ✅->clear | wasRetrying->clear |
/// | [_consecutiveFailures] | 连续 10 次 fatal | ✅->0 | wasRetrying->0 |
///
/// ## 退避表（base 延迟，实际延迟 = base × jitter × offlineMultiplier）
///
/// | 次数 | base | jitter 范围 (±25%) | 离线 ×5 |
/// |------|------|---------------------|---------|
/// | 0（首次） | 1s | 0.75~1.25s | 3.75~6.25s |
/// | 1 | 2s | 1.5~2.5s | 7.5~12.5s |
/// | 2 | 4s | 3~5s | 15~25s |
/// | 3 | 8s | 6~10s | 30~50s |
/// | 4 | 16s | 12~20s | 60~100s |
/// | 5+ | 30s | 22.5~37.5s | 112.5~187.5s |
///
/// Phase 24 (D-01~D-06):
/// - ±25% 乘性抖动（D-01/D-02），注入 Random 可测试（D-03）
/// - connectivity_plus 网络监听，离线 ×5 退避（D-04），恢复立即重试（D-06）
class ReconnectStrategy {
  static final _log = const NebulaLogger('ReconnectStrategy');

  // ── 抖动 (D-01~D-03) ──

  /// 注入 Random 供测试确定性验证（D-03，复用 ConnectionHealthMonitor 先例）。
  @visibleForTesting
  final Random random;

  // ── 网络监听 (D-04~D-06) ──

  bool _isOnline = true;
  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;

  /// 网络从离线恢复到在线时的回调（Handler 设置，触发立即重连）。
  void Function()? onNetworkRecovered;

  // ── 重连计数器 ──

  int _retryCount = 0;
  final _timestamps = <DateTime>[];
  int _consecutiveFailures = 0;

  // ── 宽限期 ──

  Timer? _graceTimer;
  bool _inGrace = false;

  // ── 常量（集中管理，见 ConnectionConfig）──

  // 退避/熔断数值统一来自 ConnectionConfig，保持单事实源。

  // ════════════════════════════════════════════════════════════════
  // 构造器
  // ════════════════════════════════════════════════════════════════

  /// 构造器。
  ///
  /// [random] 可选注入用于测试（D-03）。生产环境默认 `Random()`。
  /// 构造时自动订阅 connectivity_plus 网络状态流（D-04）。
  ReconnectStrategy({Random? random})
      : random = random ?? Random() {
    // D-04: connectivity_plus 订阅延迟到首次使用（_ensureConnectivity），
    // 避免测试环境无 Flutter binding 时构造即抛异常。
  }

  bool _connectivityInitialized = false;

  void _ensureConnectivity() {
    if (_connectivityInitialized) return;
    _connectivityInitialized = true;
    try {
      _connectivitySub = Connectivity().onConnectivityChanged.listen(
        _onConnectivityChanged,
        onError: (e) {
          _log.warning('connectivity_plus 流错误，忽略: $e');
        },
      );
    } catch (e) {
      // 测试环境或 Desktop 无 connectivity_plus 支持时
      _log.warning('connectivity_plus 初始化失败，假设永远在线: $e');
      _isOnline = true;
    }
  }

  void _onConnectivityChanged(List<ConnectivityResult> results) {
    final wasOnline = _isOnline;
    _isOnline = !results.contains(ConnectivityResult.none);

    if (!wasOnline && _isOnline) {
      _log.info(
        '网络已恢复：offline -> online，触发 onNetworkRecovered 回调 '
        '(results=$results)',
      );
      onNetworkRecovered?.call();
    } else if (wasOnline && !_isOnline) {
      _log.info('网络已断开：online -> offline，退避将 ×5 (results=$results)');
    } else {
      // 异常翻转（结果变了但 online 判定未变）也记录，便于排查 connectivity_plus
      // 在桌面端误报 offline/online 翻转导致的无效重连。
      _log.debug(
        '网络状态判定未变但收到变化事件: results=$results, '
        'wasOnline=$wasOnline, online=$_isOnline',
      );
    }
  }

  // ════════════════════════════════════════════════════════════════
  // 公共 API
  // ════════════════════════════════════════════════════════════════

  /// 当前是否被限流/熔断阻止重连。
  bool get isBlocked {
    final now = DateTime.now();
    _timestamps.removeWhere((ts) => now.difference(ts).inMinutes >= 60);
    return _timestamps.length >= ConnectionConfig.maxRetriesPerHour ||
        _consecutiveFailures >= ConnectionConfig.fatalThreshold;
  }

  /// 是否曾进行过重连（_retryCount > 0）。
  bool get wasRetrying => _retryCount > 0;

  /// 当前是否在线（来自 connectivity_plus）。
  bool get isOnline {
    _ensureConnectivity();
    return _isOnline;
  }

  /// 当前重试次数（供 BudgetExceeded 事件使用）。
  int get currentRetryCount => _retryCount;

  /// 当前窗口内重试次数（供 BudgetExceeded 事件使用）。
  int get hourlyRetryCount => _timestamps.length;

  /// 日志用的摘要信息。
  String get detail => 'retry=$_retryCount, consecutive=$_consecutiveFailures, '
      'hourly=${_timestamps.length}, inGrace=$_inGrace, online=$_isOnline';

  // ════════════════════════════════════════════════════════════════
  // 用户主动操作：完整重置
  // ════════════════════════════════════════════════════════════════

  /// 用户触发的完整重置（send/forceReconnect）。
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
  /// 返回 >=0 表示延迟秒数（已含 ±25% 抖动 + 离线 ×5 退避）。
  int scheduleDelay() {
    _ensureConnectivity();
    if (isBlocked) {
      if (_timestamps.length >= ConnectionConfig.maxRetriesPerHour) {
        _log.error(
          '已达每小时最多重连次数（${ConnectionConfig.maxRetriesPerHour}），停止调度',
        );
      }
      if (_consecutiveFailures >= ConnectionConfig.fatalThreshold) {
        _log.error(
          '连续重连失败 $_consecutiveFailures 次（阈值=${ConnectionConfig.fatalThreshold}），停止自动重连',
        );
      }
      return -1;
    }

    final baseDelay = (1 << _retryCount)
        .clamp(ConnectionConfig.backoffMinSeconds, ConnectionConfig.backoffMaxSeconds);

    // ±25% 乘性抖动 (D-01/D-02)
    final jitterFactor = 1.0 + (random.nextDouble() * 0.5 - 0.25);
    var jitteredDelay = (baseDelay * jitterFactor).round();

    // 离线退避 ×5 (D-04)
    if (!_isOnline) {
      jitteredDelay *= 5;
    }

    _log.info(
      '调度重连: 第 ${_retryCount + 1} 次, base=${baseDelay}s, '
      'jitter=${jitterFactor.toStringAsFixed(3)}, delay=${jitteredDelay}s, '
      'online=$_isOnline, $detail',
    );
    return jitteredDelay;
  }

  /// 重连尝试开始时调用（timer 回调），递增失败计数器。
  void onAttempt() {
    _retryCount++;
    _timestamps.add(DateTime.now());
    _consecutiveFailures++;
    _log.info('发起第 $_retryCount 次重连');
  }

  /// 连接成功时调用。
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

  bool startGrace(void Function() onExpired) {
    if (_inGrace) {
      _log.info('已在宽限期内 -> 直接调度重连');
      return true;
    }
    _inGrace = true;
    _log.info('启动 ${ConnectionConfig.graceDuration.inSeconds}s 宽限期');
    _graceTimer = Timer(ConnectionConfig.graceDuration, () {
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

  // ════════════════════════════════════════════════════════════════
  // dispose
  // ════════════════════════════════════════════════════════════════

  /// 取消所有订阅和定时器。
  void dispose() {
    try {
      _connectivitySub?.cancel();
    } catch (e) {
      // 测试环境可能无 Flutter binding，忽略 cancel 错误
    }
    _connectivitySub = null;
    cancelGrace();
  }
}
