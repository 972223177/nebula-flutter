import '../services/input_sanitizer.dart';
import '../tool_handlers/weather_tool_handler.dart';

/// 外部服务路由：天气关键词检测 + 城市路由 → 和风/Open-Meteo。
/// 返回 null 表示不需要外部服务介入（走正常 LLM 推理）。
///
/// NLU 通过 [InputSanitizer.parseWeatherIntent] 抽象（Layer 1: 正则），
/// 未来可替换为 LLM-NLU 实现以处理多实体场景（Layer 2）。
class ExternalServiceRouter {
  final WeatherToolHandler weather;
  final InputSanitizer sanitizer;
  final void Function()? onWeatherStart;
  final void Function()? onWeatherFail;

  ExternalServiceRouter({
    required this.weather,
    required this.sanitizer,
    this.onWeatherStart,
    this.onWeatherFail,
  });

  /// 检测输入类型并路由到对应 handler。
  /// 返回 null 表示走正常 LLM 推理（无天气意图或城市不可解析或查询失败）。
  ///
  /// 注意：天气意图已识别且城市可解析，但 [WeatherToolHandler.query] 因网络/
  /// API 故障返回 null 时，视为「查询失败」——此时通过 [onWeatherFail] 通知
  /// 上层给出反馈（U2），再由调用方回退到普通 LLM 推理，而非静默吞掉。
  Future<String?> route(String text) async {
    final intent = sanitizer.parseWeatherIntent(text);
    if (!intent.isWeatherQuery) return null;

    // 识别到天气意图但无可解析城市 → 走 LLM 推理（不强行注入错误城市）
    final city = intent.city;
    if (city.isEmpty) return null;

    onWeatherStart?.call();
    final result = await weather.query(city);
    if (result == null) onWeatherFail?.call();
    return result;
  }
}
