import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/features/ai_assistant/data/services/external_service_router.dart';
import 'package:nebula_flutter/features/ai_assistant/data/services/input_sanitizer.dart';
import 'package:nebula_flutter/features/ai_assistant/data/tool_handlers/weather_tool_handler.dart';

/// [WeatherToolHandler] 假实现：记录入参并固定返回，避免真实网络请求。
class _FakeWeatherHandler extends WeatherToolHandler {
  _FakeWeatherHandler({this.result}) : super(Dio());

  /// 固定返回结果；为 null 时模拟查询失败。
  final String? result;
  String? lastCity;

  @override
  Future<String?> query(String city) async {
    lastCity = city;
    return result;
  }
}

void main() {
  group('ExternalServiceRouter', () {
    test('识别到天气意图且可解析城市时应触发 onWeatherStart 并返回结果', () async {
      var started = false;
      final router = ExternalServiceRouter(
        weather: _FakeWeatherHandler(result: '北京：晴 25°C'),
        sanitizer: InputSanitizer(),
        onWeatherStart: () => started = true,
      );

      final result = await router.route('北京天气怎么样');

      expect(started, isTrue);
      expect(result, '北京：晴 25°C');
    });

    test('非天气意图时不应触发 onWeatherStart 且返回 null', () async {
      var started = false;
      final router = ExternalServiceRouter(
        weather: _FakeWeatherHandler(result: '北京：晴 25°C'),
        sanitizer: InputSanitizer(),
        onWeatherStart: () => started = true,
      );

      final result = await router.route('讲个笑话');

      expect(started, isFalse);
      expect(result, isNull);
    });

    test('天气意图但查询失败（返回 null）时仍应触发 onWeatherStart', () async {
      var started = false;
      final router = ExternalServiceRouter(
        weather: _FakeWeatherHandler(result: null),
        sanitizer: InputSanitizer(),
        onWeatherStart: () => started = true,
      );

      final result = await router.route('上海天气怎么样');

      // onWeatherStart 在 query 之前触发，与查询成败无关（结果由返回值表达）。
      expect(started, isTrue);
      expect(result, isNull);
    });

    test('天气意图但查询失败（返回 null）时应触发 onWeatherFail（U2）', () async {
      var failed = false;
      final router = ExternalServiceRouter(
        weather: _FakeWeatherHandler(result: null),
        sanitizer: InputSanitizer(),
        onWeatherFail: () => failed = true,
      );

      final result = await router.route('上海天气怎么样');

      // U2：查询失败不再静默——通过 onWeatherFail 通知上层给出反馈。
      expect(failed, isTrue);
      expect(result, isNull);
    });
  });
}
