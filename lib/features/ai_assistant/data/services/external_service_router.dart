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
  final void Function(String text)? onWeatherDone;
  final void Function()? onWeatherError;

  ExternalServiceRouter({
    required this.weather,
    required this.sanitizer,
    this.onWeatherStart,
    this.onWeatherDone,
    this.onWeatherError,
  });

  /// 检测输入类型并路由到对应 handler。
  /// 返回 null 表示走正常 LLM 推理（无天气意图或城市不可解析）。
  Future<String?> route(String text) async {
    final intent = sanitizer.parseWeatherIntent(text);
    if (!intent.isWeatherQuery) return null;

    // 识别到天气意图但无可解析城市 → 走 LLM 推理（不强行注入错误城市）
    final city = intent.city;
    if (city.isEmpty) return null;

    onWeatherStart?.call();
    final result = await weather.query(city);
    if (result != null) {
      onWeatherDone?.call(result);
    } else {
      onWeatherError?.call();
    }
    return result;
  }
}
