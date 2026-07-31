import 'package:nebula_flutter/core/utils/nebula_logger.dart';

/// AI 智能回复模块专用日志工具（基于 [NebulaLogger] 二次封装）。
///
/// 统一 tag 为 `AiSmartReply`，便于在日志查看器/控制台按 tag 过滤。
/// 各使用类在构造时传入自身类名 [source]，日志消息会自动附带，例如：
///
/// ```dart
/// final _aiLog = AiSmartReplyLog('ModelManager');
/// _aiLog.info('开始加载模型');
/// // 控制台输出：tag=[AiSmartReply] ... "ModelManager  开始加载模型"
/// ```
///
/// 这样既能通过 `AiSmartReply` 一次性筛出智能回复链路的所有日志，
/// 又能在每条消息里看到具体来源类名，定位更精确。
class AiSmartReplyLog {
  /// 统一的日志 tag，所有智能回复相关日志均以此过滤。
  static const String tag = 'AiSmartReply';

  static final NebulaLogger _logger = const NebulaLogger(tag);

  /// 使用类的类名，作为每条日志消息的前缀（两空格分隔）。
  final String _source;

  /// [source] 为使用本工具的类的类名（如 `'ModelManager'`）。
  const AiSmartReplyLog(this._source);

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
