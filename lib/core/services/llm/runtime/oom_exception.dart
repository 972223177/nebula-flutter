import 'package:nebula_flutter/core/services/llm/runtime/oom_monitor.dart';

/// OOM 运行时异常（RUNTIME-03 事件驱动）。
///
/// 当 [OomMonitor] 探测到 [OomSeverity.critical] 且调用方（如
/// [LocalLlmResourceManager]）判定需中断生成 / 卸载模型时抛出，供上层 Notifier
/// （如 SmartReplyProvider）捕获并转为重试 / 提示状态（如
/// `SmartReplyModelLoading(oomRetry)`）。
///
/// 不继承 [AppException]：项目异常基类为 sealed class，仅可在其声明库内扩展；
/// 本类作为本地资源条件的独立异常（`implements Exception`，与 feature 层
/// `ModelLoadException` 同构），不携带传输层错误码，仅透出 [severity] 与
/// [availableBytes] 供上层决策释放粒度。
///
/// 本文件为纯 Dart，**不 import package:flutter**。
class OomException implements Exception {
  /// 触发时的 OOM 严重度。
  final OomSeverity severity;

  /// 触发时的可用内存字节数。
  final int availableBytes;

  /// 错误描述。
  final String message;

  OomException(this.severity, this.availableBytes)
      : message = '内存不足（OOM）：severity=$severity, '
            'available=${(availableBytes / (1024 * 1024)).toStringAsFixed(0)}MB';

  @override
  String toString() => message;
}
