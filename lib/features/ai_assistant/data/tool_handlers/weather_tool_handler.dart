import 'package:dio/dio.dart';

import '../tool_handlers/api_keys.dart';

/// 天气查询 Handler：和风天气（主）→ Open-Meteo（降级）。
class WeatherToolHandler {
  static const _qweatherKey = ApiKeys.qweather;
  final Dio _dio;

  WeatherToolHandler(this._dio);

  // ── 天气代码映射 ──

  static const Map<String, String> qweatherCodeMap = {
    '100': '晴', '101': '多云', '102': '少云', '103': '晴间多云',
    '104': '阴', '300': '阵雨', '301': '强阵雨', '302': '雷阵雨',
    '305': '小雨', '306': '中雨', '307': '大雨', '309': '毛毛雨',
    '400': '小雪', '401': '中雪', '402': '大雪',
    '500': '雾', '501': '雾霾', '502': '霾', '503': '扬沙',
  };

  static const Map<int, String> openMeteoCodeMap = {
    0: '晴', 1: '少云', 2: '多云', 3: '阴',
    45: '雾', 51: '小雨', 53: '中雨', 55: '大雨',
    61: '小雨', 63: '中雨', 65: '大雨',
    71: '小雪', 73: '中雪', 75: '大雪', 95: '雷暴',
  };

  /// 查询城市天气。返回格式化文本，失败返回 null。
  Future<String?> query(String city) async {
    if (city.isEmpty) return null;

    // 优先和风
    try {
      return await _qweatherQuery(city).timeout(const Duration(seconds: 8));
    } on Object {
      // 降级到 Open-Meteo
      try {
        return await _openMeteoQuery(city).timeout(const Duration(seconds: 10));
      } on Object {
        return null;
      }
    }
  }

  // ── 和风天气 ──

  Future<String> _qweatherQuery(String city) async {
    // 1. 城市搜索
    final geoResp = await _dio.get(
      'https://geoapi.qweather.com/v2/city/lookup',
      queryParameters: {'location': city, 'key': _qweatherKey},
      options: Options(
        sendTimeout: const Duration(seconds: 5),
        receiveTimeout: const Duration(seconds: 5),
        followRedirects: false,
      ),
    );
    final locations = (geoResp.data['location'] as List?) ?? [];
    if (locations.isEmpty) return '$city：未找到该城市';
    final locationId = locations.first['id'] as String;

    // 2. 实时天气
    final nowResp = await _dio.get(
      'https://devapi.qweather.com/v7/weather/now',
      queryParameters: {'location': locationId, 'key': _qweatherKey},
      options: Options(
        sendTimeout: const Duration(seconds: 5),
        receiveTimeout: const Duration(seconds: 5),
        followRedirects: false,
      ),
    );
    final now = nowResp.data['now'] as Map<String, dynamic>? ?? {};
    final temp = now['temp'] ?? '?';
    final text = qweatherCodeMap[now['icon']?.toString()] ?? now['text'] ?? '未知';

    // 3. 3 天预报
    final forecastResp = await _dio.get(
      'https://devapi.qweather.com/v7/weather/3d',
      queryParameters: {'location': locationId, 'key': _qweatherKey},
      options: Options(
        sendTimeout: const Duration(seconds: 5),
        receiveTimeout: const Duration(seconds: 5),
        followRedirects: false,
      ),
    );
    final dailyList = (forecastResp.data['daily'] as List?) ?? [];
    final forecastParts = <String>[];
    for (final d in dailyList.take(3)) {
      final dText = qweatherCodeMap[d['iconDay']?.toString()] ?? d['textDay'] ?? '?';
      forecastParts.add('${d['fxDate']}: $dText ${d['tempMin']}~${d['tempMax']}°C');
    }

    return '$city当前$text，$temp°C。未来三天：${forecastParts.join('；')}';
  }

  // ── Open-Meteo（备用） ──

  Future<String> _openMeteoQuery(String city) async {
    // 1. Geocoding
    final geoResp = await _dio.get(
      'https://geocoding-api.open-meteo.com/v1/search',
      queryParameters: {'name': city, 'count': '1', 'language': 'zh'},
      options: Options(
        sendTimeout: const Duration(seconds: 5),
        receiveTimeout: const Duration(seconds: 5),
        followRedirects: false,
      ),
    );
    final results = (geoResp.data['results'] as List?) ?? [];
    if (results.isEmpty) return '$city：未找到该城市';
    final lat = results.first['latitude'];
    final lon = results.first['longitude'];

    // 2. 天气预报
    final weatherResp = await _dio.get(
      'https://api.open-meteo.com/v1/forecast',
      queryParameters: {
        'latitude': lat,
        'longitude': lon,
        'current': 'temperature_2m,weather_code',
        'daily': 'weather_code,temperature_2m_max,temperature_2m_min',
        'timezone': 'auto',
        'forecast_days': '3',
      },
      options: Options(
        sendTimeout: const Duration(seconds: 5),
        receiveTimeout: const Duration(seconds: 5),
        followRedirects: false,
      ),
    );
    final current = weatherResp.data['current'] as Map<String, dynamic>? ?? {};
    final temp = current['temperature_2m']?.toString() ?? '?';
    final code = (current['weather_code'] as int?) ?? -1;
    final text = openMeteoCodeMap[code] ?? '未知天气';

    return '$city当前$text，$temp°C';
  }
}
