import '../services/input_sanitizer.dart';
import '../tool_handlers/weather_tool_handler.dart';

/// 外部服务路由：天气关键词检测 + 温度状 Provider 更新。
/// 返回 null 表示不需要外部服务介入（走正常 LLM 推理）。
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
  /// 返回 null 表示走正常 LLM 推理。
  Future<String?> route(String text) async {
    if (!sanitizer.isWeatherQuery(text)) return null;

    final city = sanitizer.extractCity(text);
    if (city.isEmpty) return null; // 盲发天气关键词但无城市名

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
