import 'dart:async';
import 'dart:io' show stdout, stderr;

import 'package:flutter/foundation.dart' show debugPrint;

// ──────────────────────────────────────────────
// 日志级别枚举
// ──────────────────────────────────────────────

/// 日志级别，按严重程度升序。
enum LogLevel {
  /// 调试日志，仅在 debug 模式打印。
  debug(0, 'DEBUG'),

  /// 详细信息，记录正常操作流。
  info(1, 'INFO'),

  /// 警告，值得关注但不影响功能。
  warning(2, 'WARN'),

  /// 错误，功能不可用但应用可继续运行。
  error(3, 'ERROR'),

  /// 致命错误，应用即将退出。
  fatal(4, 'FATAL');

  final int value;
  final String label;
  const LogLevel(this.value, this.label);

  bool operator >=(LogLevel other) => value >= other.value;
}

// ──────────────────────────────────────────────
// APM 上传器抽象
// ──────────────────────────────────────────────

/// APM 平台上传器接口。
///
/// 实现此接口可将日志上传到指定 APM 平台（如 Sentry、Datadog 等）。
abstract class ApmUploader {
  /// 上传单条日志。
  Future<void> upload({
    required LogLevel level,
    required String tag,
    required String message,
    Object? error,
    StackTrace? stackTrace,
    DateTime? timestamp,
  });

  /// 批量上传日志。
  Future<void> uploadBatch(List<ApmLogEntry> entries);

  /// 释放资源。
  Future<void> dispose() async {}
}

/// APM 日志条目，用于批量上传。
class ApmLogEntry {
  final LogLevel level;
  final String tag;
  final String message;
  final Object? error;
  final StackTrace? stackTrace;
  final DateTime timestamp;

  ApmLogEntry({
    required this.level,
    required this.tag,
    required this.message,
    this.error,
    this.stackTrace,
    DateTime? timestamp,
  }) : timestamp = timestamp ?? DateTime.now();
}

// ──────────────────────────────────────────────
// 内存日志缓冲（供 LogViewerPage 读取）
// ──────────────────────────────────────────────

/// 内存日志条目，与 [ApmLogEntry] 解耦，避免日志查看器依赖 APM 结构。
class LogEntry {
  /// 进程内自增稳定标识，用于 UI 层（如 LogViewerPage 展开态）按"条目身份"
  /// 而非"列表索引"记录状态，避免日志新增导致索引漂移错位。
  static int _nextId = 0;

  final int id;
  final DateTime timestamp;
  final LogLevel level;
  final String tag;
  final String message;
  final Object? error;
  final StackTrace? stackTrace;

  LogEntry({
    required this.timestamp,
    required this.level,
    required this.tag,
    required this.message,
    this.error,
    this.stackTrace,
  }) : id = _nextId++;
}

/// 环形日志缓冲区，存储最近 [maxSize] 条日志。
class LogBuffer {
  static const int maxSize = 2000;

  static final List<LogEntry> _entries = [];

  /// 只读访问日志列表。
  static List<LogEntry> get entries => List.unmodifiable(_entries);

  /// 添加一条日志，超过上限时移除最旧记录。
  static void add(LogEntry entry) {
    _entries.add(entry);
    while (_entries.length > maxSize) {
      _entries.removeAt(0);
    }
  }

  /// 清空缓冲区（测试用）。
  static void clear() => _entries.clear();
}

// ──────────────────────────────────────────────
// NebulaLogger 核心
// ──────────────────────────────────────────────

/// Nebula 日志管理工具。
///
/// ## 特性
/// - 按模块/标签分类的日志记录
/// - 不同日志级别自动着色（ANSI 颜色编码）
/// - 可选的 APM 平台上传（通过 [ApmUploader] 接口实现）
/// - 全局日志级别控制
/// - 时间戳和调用位置信息
///
/// ## 基本用法
/// ```dart
/// final log = NebulaLogger('GrpcEngine');
/// log.info('gRPC 已连接');
/// log.warning('请求失败: code=1001');
/// log.error('连接异常', error: e, stackTrace: s);
/// ```
///
/// ## 配置 APM 上传
/// ```dart
/// NebulaLogger.apmUploader = SentryApmUploader();
/// ```
class NebulaLogger {
  /// 全局日志级别。低于此级别的日志将被忽略。
  /// 默认：release 模式为 [LogLevel.info]，debug 模式为 [LogLevel.debug]。
  static LogLevel level = _defaultLevel();

  /// APM 上传器实例。不为 null 时会异步上传日志。
  static ApmUploader? apmUploader;

  /// 日志上传缓冲队列大小，达到后自动批量上传。
  /// 设为 0 则单条实时上传。
  static int batchSize = 10;

  /// 是否在控制台打印日志。设为 false 可关闭控制台输出。
  static bool enableConsole = true;

  /// 标签，标识日志来源模块。
  final String tag;

  static final List<ApmLogEntry> _buffer = [];

  static LogLevel _defaultLevel() {
    bool debugMode = false;
    assert(() {
      debugMode = true;
      return true;
    }());
    return debugMode ? LogLevel.debug : LogLevel.info;
  }

  /// 创建一个指定 [tag] 的日志器。
  const NebulaLogger(this.tag);

  /// 便捷构造：从 [Type] 自动提取标签名。
  factory NebulaLogger.fromType(Type type) =>
      NebulaLogger(type.toString().split('.').last);

  // ──────── 日志方法 ────────

  /// 记录 debug 级别日志（仅 debug 模式）。
  void debug(String message) => _log(LogLevel.debug, message);

  /// 记录 info 级别日志。
  void info(String message) => _log(LogLevel.info, message);

  /// 记录 warning 级别日志。
  void warning(String message) => _log(LogLevel.warning, message);

  /// 记录 error 级别日志。
  void error(String message, {Object? error, StackTrace? stackTrace}) =>
      _log(LogLevel.error, message, error: error, stackTrace: stackTrace);

  /// 记录 fatal 级别日志。
  void fatal(String message, {Object? error, StackTrace? stackTrace}) =>
      _log(LogLevel.fatal, message, error: error, stackTrace: stackTrace);

  // ──────── 核心 ────────

  void _log(
    LogLevel level,
    String message, {
    Object? error,
    StackTrace? stackTrace,
  }) {
    if (level.value < NebulaLogger.level.value) return;

    final timestamp = DateTime.now();

    // 写入内存缓冲（供 LogViewerPage 读取）
    LogBuffer.add(LogEntry(
      timestamp: timestamp,
      level: level,
      tag: tag,
      message: message,
      error: error,
      stackTrace: stackTrace,
    ));

    // 控制台输出
    if (enableConsole) {
      _printToConsole(level, timestamp, message, error, stackTrace);
    }

    // APM 上传
    if (apmUploader != null) {
      _buffer.add(ApmLogEntry(
        level: level,
        tag: tag,
        message: message,
        error: error,
        stackTrace: stackTrace,
        timestamp: timestamp,
      ));
      if (batchSize <= 0 || _buffer.length >= batchSize) {
        _flushBuffer();
      }
    }
  }

  void _printToConsole(
    LogLevel level,
    DateTime timestamp,
    String message,
    Object? error,
    StackTrace? stackTrace,
  ) {
    final timeStr = _formatTimestamp(timestamp);
    final tagStr = '[${tag.padRight(12)}]';

    // ANSI 颜色码：仅当输出终端支持时才上色，否则输出纯文本，
    // 避免在非 TTY 环境（如 IDE 调试控制台 / iOS 模拟器 stdout 捕获）里
    // 把转义码原样打印成一堆 `\x1B[36m` 符号。
    final ansi = stdout.supportsAnsiEscapes || stderr.supportsAnsiEscapes;
    const esc = '\x1B[';
    final grey = ansi ? '${esc}90m' : '';
    final cyan = ansi ? '${esc}36m' : '';
    final green = ansi ? '${esc}32m' : '';
    final yellow = ansi ? '${esc}33m' : '';
    final red = ansi ? '${esc}31m' : '';
    final magenta = ansi ? '${esc}35m' : '';
    final white = ansi ? '${esc}97m' : '';
    final bgRed = ansi ? '${esc}41m' : '';
    final reset = ansi ? '${esc}0m' : '';

    final (levelStr, msgColor) = switch (level) {
      LogLevel.debug  => ('$grey[DEBUG]$reset', '$grey$message$reset'),
      LogLevel.info   => ('$green[INFO ]$reset', message),
      LogLevel.warning => ('$yellow[WARN ]$reset', '$yellow$message$reset'),
      LogLevel.error  => ('$red[ERROR]$reset', '$red$message$reset'),
      LogLevel.fatal  => ('$bgRed$white[FATAL]$reset', '$red$message$reset'),
    };

    final timeColor = '$cyan$timeStr$reset';
    final tagColor = '$magenta$tagStr$reset';

    debugPrint('$timeColor $tagColor $levelStr $msgColor');

    if (error != null) {
      debugPrint('$timeColor $tagColor [${level.label}] $red$error$reset');
    }
    if (stackTrace != null && level.value >= LogLevel.error.value) {
      debugPrint(stackTrace.toString());
    }
  }

  static void _flushBuffer() {
    if (_buffer.isEmpty || apmUploader == null) return;
    final batch = List<ApmLogEntry>.from(_buffer);
    _buffer.clear();
    unawaited(_doUpload(batch));
  }

  static Future<void> _doUpload(List<ApmLogEntry> batch) async {
    try {
      if (batch.length == 1) {
        await apmUploader!.upload(
          level: batch[0].level,
          tag: batch[0].tag,
          message: batch[0].message,
          error: batch[0].error,
          stackTrace: batch[0].stackTrace,
          timestamp: batch[0].timestamp,
        );
      } else {
        await apmUploader!.uploadBatch(batch);
      }
    } catch (e) {
      debugPrint('[NebulaLogger] APM upload failed: $e');
    }
  }

  /// 手动触发缓冲队列上传。
  static Future<void> flush() async {
    if (_buffer.isNotEmpty && apmUploader != null) {
      final batch = List<ApmLogEntry>.from(_buffer);
      _buffer.clear();
      await _doUpload(batch);
    }
  }

  static String _formatTimestamp(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    final s = dt.second.toString().padLeft(2, '0');
    final ms = dt.millisecond.toString().padLeft(3, '0');
    return '$h:$m:$s.$ms';
  }
}

/// 便捷顶层函数：快速创建 NebulaLogger 实例。
///
/// 用法：
/// ```dart
/// final log = $nebulaLogger('GrpcEngine');
/// log.info('消息');
/// ```
NebulaLogger nebulaLogger(String tag) => NebulaLogger(tag);
