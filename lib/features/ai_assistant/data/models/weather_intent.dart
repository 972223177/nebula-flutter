/// 天气查询意图（NLU 抽象层）。
///
/// 简单场景（"北京天气"、"今天天气"）由 [RegexWeatherIntentParser] 解析。
/// 复杂场景（"上海明天下班6点会不会下雨"）由 [LlmWeatherIntentParser] 解析。
///
/// 当前默认仅实现 Regex 解析器（Layer 1），LLM-NLU 解析器作为未来扩展点。
abstract class WeatherIntent {
  /// 是否是天气查询意图
  bool get isWeatherQuery;

  /// 城市名（无法识别返回 '' 触发 LLM 推理兜底）
  String get city;

  /// 时间描述（今天/明天/后天/具体日期，无识别返回 '今天'）
  String get when;
}

/// 默认实现：未知。
class UnknownWeatherIntent implements WeatherIntent {
  const UnknownWeatherIntent();
  @override
  bool get isWeatherQuery => false;
  @override
  String get city => '';
  @override
  String get when => '今天';
}

/// 已识别但缺城市（触发走 LLM）。
class WeatherIntentWithoutCity implements WeatherIntent {
  @override
  final String when;
  const WeatherIntentWithoutCity({this.when = '今天'});
  @override
  bool get isWeatherQuery => true;
  @override
  String get city => '';
}

/// 完整识别结果。
class ResolvedWeatherIntent implements WeatherIntent {
  @override
  final String city;
  @override
  final String when;
  const ResolvedWeatherIntent({required this.city, this.when = '今天'});
  @override
  bool get isWeatherQuery => true;
}
