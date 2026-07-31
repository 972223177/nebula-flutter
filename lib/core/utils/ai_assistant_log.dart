import 'package:nebula_flutter/core/utils/nebula_logger.dart';

/// AI 助手模块专用日志工具（基于 [NebulaLogger] 二次封装）。
///
/// 统一 tag 为 `AiAssistant`，便于在日志查看器/控制台按 tag 过滤。
/// 各使用类在构造时传入自身类名 [source]，日志消息会自动附带，例如：
///
/// ```dart
/// final _log = AiAssistantLog('AiAssistantNotifier');
/// _log.info('开始推理');
/// // 控制台输出：tag=[AiAssistant] ... "AiAssistantNotifier  开始推理"
/// ```
///
/// 这样既能通过 `AiAssistant` 一次性筛出 AI 助手链路的所有日志，
/// 又能在每条消息里看到具体来源类名。
class AiAssistantLog {
  /// 统一的日志 tag，所有 AI 助手相关日志均以此过滤。
  static const String tag = 'AiAssistant';

  static final NebulaLogger _logger = const NebulaLogger(tag);

  /// 使用类的类名，作为每条日志消息的前缀（两空格分隔）。
  final String _source;

  /// [source] 为使用本工具的类的类名（如 `'AiAssistantNotifier'`）。
  const AiAssistantLog(this._source);

  /// 记录 debug 级别日志（仅 debug 模式）。
  void debug(String message) => _logger.debug('$_source  $message');

  /// 记录 info 级别日志。
  void info(String message) => _logger.info('$_source  $message');

  /// 记录 warning 级别日志。
  void warning(String message) => _logger.warning('$_source  $message');

  /// 记录 error 级别日志。
  void error(String message, {Object? error, StackTrace? stackTrace}) =>
      _logger.error('$_source  $message', error: error, stackTrace: stackTrace);

  /// 记录 fatal 级别日志。
  void fatal(String message, {Object? error, StackTrace? stackTrace}) =>
      _logger.fatal('$_source  $message', error: error, stackTrace: stackTrace);
}
