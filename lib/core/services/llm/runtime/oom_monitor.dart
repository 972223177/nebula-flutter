import 'dart:async';

import 'package:nebula_flutter/core/services/platform_capability/platform_capability_interface.dart';

/// OOM 严重度（核心层事件用）。
enum OomSeverity {
  /// 内存充足，正常推理。
  safe,

  /// 内存紧张（<150MB），推理可能变慢，不暂停。
  warning,

  /// 内存严重不足（<80MB），应释放模型/暂停生成。
  critical,
}

/// OOM 事件（状态跨阈时 emit）。
class OomEvent {
  /// 当前严重度。
  final OomSeverity severity;

  /// 触发时的可用内存字节数（供调用方决策释放粒度）。
  final int availableBytes;

  const OomEvent(this.severity, this.availableBytes);

  @override
  String toString() => 'OomEvent($severity, ${(availableBytes / (1024 * 1024)).toStringAsFixed(0)}MB)';
}

/// 核心层 OOM 运行时监控（RUNTIME-03，事件驱动、懒启动）。
///
/// 直接轮询注入的 [PlatformCapabilityDetector.getAvailableMemoryBytes()]（真实
/// 可用内存，区别于 [detect] 的总内存口径），2s 间隔。**仅在状态跨阈变化时**
/// emit [OomEvent]，避免同一状态重复推送。
///
/// 与 `features/ai/data/oom_monitor.dart`（UI Banner 取向、构造即 startPolling、
/// 用 [ValueNotifier] 驱动 Banner、无 onOom Stream）当前**暂共存**：本类面向
/// Agent/Skill 的运行时事件响应（如 [LocalLlmResourceManager] 订阅后主动 unload），
/// feature 层 OomMonitor 面向 UI 展示。两条独立 OOM 防线（加载门控 + 运行时监控）
/// 策同构、源相同（[getAvailableMemoryBytes]）。
///
/// **合并意图（见 ROADMAP D7）**：`features/ai/data/oom_monitor.dart` 属冗余，
/// 不保留为长期设计。当后续 phase 不再对本 runtime OomMonitor 追加补充能力时，
/// 应将 feature 层 OomMonitor 并入本核心文件（UI Banner 改为订阅本类的 [onOom]
/// Stream），删除 `features/ai/data/oom_monitor.dart`，消除「同一 OOM 事实两处轮询」
/// 的冗余。**当前未合并**是因为 feature 层仍驱动 `MemoryWarningBanner`，且需先确认
/// 后续 phase 不向本 runtime OomMonitor 追加 supplement（合并前不得破坏 UI Banner）。
///
/// 本文件为纯 Dart，**不 import package:flutter**（用 dart:async 的 [Stream]/
/// [StreamController] 而非 [ValueNotifier]，避免 UI 依赖渗透核心层）。
class OomMonitor {
  final PlatformCapability _detector;

  /// 当前 OOM 状态（启动时视为 safe，未轮询前不 emit）。
  OomSeverity _current = OomSeverity.safe;

  Timer? _timer;
  bool _disposed = false;
  bool _started = false;

  /// 跨阈事件流（懒启动前为「永不 emit」的 stream）。
  final StreamController<OomEvent> _controller =
      StreamController<OomEvent>.broadcast();

  /// 构造注入 detector（不直接耦合 [PlatformCapabilityDetector] 具体类）。
  OomMonitor(this._detector);

  /// 懒启动：首次调用立即采样一次建立基线，再挂 2s 轮询 Timer；重复调用幂等。
  void start() {
    if (_started || _disposed) return;
    _started = true;
    // 立即采样一次：让订阅方尽快拿到当前状态（若跨阈立即 emit），而非空等首个
    // 周期（2s）。避免 UI/资源管理层在启动后 2s 内对 critical 无知。
    unawaited(_poll());
    _timer = Timer.periodic(const Duration(seconds: 2), (_) => _poll());
  }

  /// 停止轮询（取消 Timer，不再 emit）。
  void stop() {
    _started = false;
    _timer?.cancel();
    _timer = null;
  }

  /// 跨阈事件流。start() 前订阅不会收到任何事件；start() 后状态跨阈 emit。
  Stream<OomEvent> get onOom => _controller.stream;

  /// 轮询系统可用内存并判定三态；跨阈时 emit 事件。
  Future<void> _poll() async {
    try {
      final bytes = await _detector.getAvailableMemoryBytes();
      // stop() 后才 dispose 前可能有在途 poll；用 !_started 兜底，避免停止后误发事件。
      if (_disposed || !_started) return;
      final next = _classify(bytes);
      if (next != _current) {
        _current = next;
        if (!_controller.isClosed) {
          _controller.add(OomEvent(next, bytes));
        }
      }
    } catch (_) {
      // 轮询异常不 emit、不 crash（调用方另有加载门控兜底）。
    }
  }

  OomSeverity _classify(int bytes) {
    if (bytes < 80 * 1024 * 1024) return OomSeverity.critical;
    if (bytes < 150 * 1024 * 1024) return OomSeverity.warning;
    return OomSeverity.safe;
  }

  /// 释放资源：停止轮询并关闭流控制器。
  void dispose() {
    _disposed = true;
    _started = false;
    _timer?.cancel();
    _timer = null;
    if (!_controller.isClosed) _controller.close();
  }
}
