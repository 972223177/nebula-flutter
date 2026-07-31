import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:nebula_flutter/core/services/llm/llm_memory_gate.dart';
import 'package:nebula_flutter/core/services/platform_capability/platform_capability_detector.dart';
import 'package:nebula_flutter/core/utils/nebula_logger.dart';
import 'package:nebula_flutter/features/model_management/data/models/model_info.dart';

/// OOM 状态三态。
sealed class OomStatus {
  const OomStatus();
}

/// 内存充足，正常推理。
final class OomStatusSafe extends OomStatus {
  const OomStatusSafe();
}

/// 内存紧张（<150MB），推理可能变慢，不暂停。
final class OomStatusWarning extends OomStatus {
  const OomStatusWarning();
}

/// 内存严重不足（<80MB），已暂停 AI 回复，需释放内存。
final class OomStatusCritical extends OomStatus {
  const OomStatusCritical();
}

/// 加载前内存预检失败异常（SVC-04，含精确 MB 数值）。
class OomPrecheckException implements Exception {
  /// 错误描述（含「需要 X MB / 可用 Y MB」）。
  final String message;

  OomPrecheckException(this.message);

  @override
  String toString() => message;
}

/// OOM 运行时监控（2s 轮询系统可用 RAM，三态判定）。
///
/// 仅依赖注入的 [PlatformCapabilityDetector]（通过 [getAvailableMemoryBytes]
/// 取真实可用内存，区别于 [detect] 的总内存口径），不直接耦合 [ModelManager]——
/// 恢复动作由 OomBanner 的 onRecover 回调经 provider 委托。
class OomMonitor {
  static final _log = const NebulaLogger('OomMonitor');

  final PlatformCapabilityDetector _detector;

  /// 当前 OOM 状态（供 UI ValueListenableBuilder 订阅）。
  final ValueNotifier<OomStatus> status = ValueNotifier(const OomStatusSafe());

  Timer? _timer;
  bool _disposed = false;

  /// 构造注入 detector 并立即启动 2s 轮询。
  ///
  /// [startPolling] 默认 true；测试或特殊场景可传 false 禁用周期轮询
  ///（避免无 UI 消费时产生无主 Timer）。
  OomMonitor(this._detector, {bool startPolling = true}) {
    if (startPolling) _start();
  }

  void _start() {
    _log.info('OOM 监控启动 (2s 轮询)');
    _timer = Timer.periodic(const Duration(seconds: 2), (_) => _poll());
  }

  /// 轮询系统可用内存并判定三态。异常仅 log，不改 status（不 crash）。
  Future<void> _poll() async {
    try {
      final bytes = await _detector.getAvailableMemoryBytes();
      // 轮询为异步：dispose() 可能在 await 期间已执行并销毁 status，
      // 写已 dispose 的 ValueNotifier 会抛 FlutterError，故先判 _disposed。
      if (_disposed) return;
      final next = _classify(bytes);
      if (next != status.value) {
        _log.info(
          'OOM 状态切换: ${status.value} → $next '
          '(可用 ${(bytes / (1024 * 1024)).toStringAsFixed(0)}MB)',
        );
      }
      status.value = next;
    } catch (e) {
      _log.warning('OOM 轮询失败: $e');
    }
  }

  OomStatus _classify(int bytes) {
    if (bytes < 80 * 1024 * 1024) return const OomStatusCritical();
    if (bytes < 150 * 1024 * 1024) return const OomStatusWarning();
    return const OomStatusSafe();
  }

  /// 加载前预检：累加 chat + embed 两模型体积，不足时抛 [OomPrecheckException]
  /// 含精确 MB 数值（SVC-04「弹窗显示精确数值」由调用方捕获展示）。
  ///
  /// 注意：常规加载路径的累加门控实际由 [ModelManager.load] 执行（core 层不能
  /// 反向依赖 features/ai，故不在此处被调用）。本方法作为「按需显式预检」工具保留，
  /// 与 [ModelManager.load] 共用 [canLoadModel] + [PlatformCapabilityDetector.getAvailableMemoryBytes]
  /// 原语，二者构成「加载门控」+「运行时监控」两条独立 OOM 防线（09-07）。
  Future<void> assertCanLoad(
    ModelInfo chatModel, {
    ModelInfo? embedModel,
  }) async {
    final totalBytes = chatModel.sizeBytes + (embedModel?.sizeBytes ?? 0);
    final available = await _detector.getAvailableMemoryBytes();
    if (!canLoadModel(
      availableRamBytes: available,
      modelFileSizeBytes: totalBytes,
    )) {
      final neededMb = (totalBytes * 1.3 + 200 * 1024 * 1024) / (1024 * 1024);
      final haveMb = available / (1024 * 1024);
      throw OomPrecheckException(
        '内存不足：需要 ${neededMb.toStringAsFixed(0)}MB，可用 '
        '${haveMb.toStringAsFixed(0)}MB',
      );
    }
  }

  /// 释放资源（Provider onDispose 调用）：取消 Timer + dispose 状态器，防泄漏。
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _timer = null;
    status.dispose();
  }
}
