import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/services/llm/llm_providers.dart';
import 'package:nebula_flutter/features/ai/data/oom_monitor.dart';

/// OOM 监控 Provider（09-07 SVC-04）。
///
/// keepAlive 单例（普通 Provider 默认即 keepAlive）；构造即启动 2s 轮询，
/// [Ref.onDispose] 在容器销毁时取消 Timer + dispose 状态器，防泄漏。
final oomMonitorProvider = Provider<OomMonitor>((ref) {
  final m = OomMonitor(ref.watch(platformCapabilityDetectorProvider));
  ref.onDispose(m.dispose);
  return m;
});
