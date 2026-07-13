import 'package:dio/dio.dart';

import '../tool_handlers/api_keys.dart';

/// 天气查询 Handler：和风天气（主）→ Open-Meteo（降级）。
///
/// 支持接口（与控制台已启用一致）：GeoAPI / 分钟降水 / 空气质量 /
/// 天气预报 / 天气预警 / 天气指数 / 天文。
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

  /// 和风 request 通用 Options。
  static final _qOptions = Options(
    sendTimeout: const Duration(seconds: 5),
    receiveTimeout: const Duration(seconds: 5),
    followRedirects: false,
  );

  /// 查询城市天气。返回格式化文本，失败返回 null。
  Future<String?> query(String city) async {
    if (city.isEmpty) return null;

    // 优先和风
    try {
      return await _qweatherQuery(city).timeout(const Duration(seconds: 15));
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
    // 1. 城市搜索（GeoAPI）
    final geoResp = await _dio.get(
      'https://geoapi.qweather.com/v2/city/lookup',
      queryParameters: {'location': city, 'key': _qweatherKey},
      options: _qOptions,
    );
    final locations = (geoResp.data['location'] as List?) ?? [];
    if (locations.isEmpty) return '$city：未找到该城市';
    final locationId = locations.first['id'] as String;
    final admin = locations.first['adm1'] as String? ?? ''; // 省/直辖市名
    final cityName = locations.first['name'] as String? ?? city;

    // 并行查询所有已启用接口
    final results = await Future.wait([
      _qNow(locationId),
      _qForecast(locationId),
      _qMinutely(locationId),
      _qAir(locationId),
      _qWarning(locationId),
      _qIndices(locationId),
      _qAstronomy(locationId),
    ], eagerError: false);

    // 组合结果：去掉 null，拼接
    final parts = <String>[];
    parts.add(cityName);
    if (admin.isNotEmpty) parts[0] = '$cityName（$admin）';
    for (final r in results) {
      if (r != null) parts.add(r);
    }
    return parts.join('\n');
  }

  /// 实时天气。
  Future<String?> _qNow(String id) async {
    try {
      final resp = await _dio.get(
        'https://devapi.qweather.com/v7/weather/now',
        queryParameters: {'location': id, 'key': _qweatherKey},
        options: _qOptions,
      );
      final now = resp.data['now'] as Map<String, dynamic>? ?? {};
      final temp = now['temp'] ?? '?';
      final feels = now['feelsLike'] ?? '?';
      final text = qweatherCodeMap[now['icon']?.toString()] ?? now['text'] ?? '未知';
      return '当前$text，$temp°C（体感$feels°C）';
    } on Object {
      return null;
    }
  }

  /// 3 天预报。
  Future<String?> _qForecast(String id) async {
    try {
      final resp = await _dio.get(
        'https://devapi.qweather.com/v7/weather/3d',
        queryParameters: {'location': id, 'key': _qweatherKey},
        options: _qOptions,
      );
      final dailyList = (resp.data['daily'] as List?) ?? [];
      if (dailyList.isEmpty) return null;
      final parts = <String>['未来三天：'];
      for (final d in dailyList.take(3)) {
        final dText = qweatherCodeMap[d['iconDay']?.toString()] ?? d['textDay'] ?? '?';
        final nText = qweatherCodeMap[d['iconNight']?.toString()] ?? d['textNight'] ?? '?';
        parts.add('${d['fxDate']}: $dText${nText != dText ? '夜$nText' : ''} ${d['tempMin']}~${d['tempMax']}°C');
      }
      return parts.join('；');
    } on Object {
      return null;
    }
  }

  /// 分钟降水（未来 2 小时）。
  Future<String?> _qMinutely(String id) async {
    try {
      final resp = await _dio.get(
        'https://devapi.qweather.com/v7/minutely/5m',
        queryParameters: {'location': id, 'key': _qweatherKey},
        options: _qOptions,
      );
      final summary = resp.data['summary'] as String?;
      if (summary == null || summary.isEmpty) return null;
      return '分钟降水：$summary';
    } on Object {
      return null;
    }
  }

  /// 空气质量。
  Future<String?> _qAir(String id) async {
    try {
      final resp = await _dio.get(
        'https://devapi.qweather.com/v7/air/now',
        queryParameters: {'location': id, 'key': _qweatherKey},
        options: _qOptions,
      );
      final now = resp.data['now'] as Map<String, dynamic>? ?? {};
      final aqi = now['aqi'] ?? '?';
      final level = now['level'] ?? '?';
      final primary = now['primary'] ?? '';
      final pm25 = now['pm2p5'] ?? '?';
      final parts = <String>['空气质量：AQI $aqi（等级$level）'];
      if (primary.isNotEmpty) parts.last += '，首要污染物$primary';
      parts.last += '，PM2.5 $pm25μg/m³';
      return parts.join('');
    } on Object {
      return null;
    }
  }

  /// 天气预警。
  Future<String?> _qWarning(String id) async {
    try {
      final resp = await _dio.get(
        'https://devapi.qweather.com/v7/warning/now',
        queryParameters: {'location': id, 'key': _qweatherKey},
        options: _qOptions,
      );
      final list = resp.data['warning'] as List? ?? [];
      if (list.isEmpty) return '天气预警：无';
      final parts = <String>['天气预警：'];
      for (final w in list.take(3)) {
        final title = w['title'] as String? ?? '';
        final level = w['level'] as String? ?? '';
        final text = w['text'] as String? ?? '';
        parts.add('$title（$level）：$text');
      }
      return parts.join('\n');
    } on Object {
      return null;
    }
  }

  /// 生活指数（穿衣 / 紫外线 / 感冒 / 运动 / 洗车 / 旅游）。
  Future<String?> _qIndices(String id) async {
    try {
      final resp = await _dio.get(
        'https://devapi.qweather.com/v7/indices/1d',
        queryParameters: {
          'location': id,
          'key': _qweatherKey,
          'type': '1,2,5,6,9,3', // 穿衣,紫外线,感冒,运动,旅游,洗车
        },
        options: _qOptions,
      );
      final list = resp.data['daily'] as List? ?? [];
      if (list.isEmpty) return null;
      final parts = <String>['生活指数：'];
      for (final item in list.take(6)) {
        final name = item['name'] as String? ?? '';
        final level = item['level'] as String? ?? '';
        final category = item['category'] as String? ?? '';
        if (name.isNotEmpty) {
          parts.add('$name：$level $category');
        }
      }
      return parts.join('；');
    } on Object {
      return null;
    }
  }

  /// 天文（日出日落、月相）。
  Future<String?> _qAstronomy(String id) async {
    try {
      final today = _todayStr();

      // 日出日落（顶层字符串，非嵌套）
      final sunResp = await _dio.get(
        'https://devapi.qweather.com/v7/astronomy/sunrise',
        queryParameters: {'location': id, 'date': today, 'key': _qweatherKey},
        options: _qOptions,
      );
      final sunrise = _extractTime(sunResp.data['sunrise'] as String?);
      final sunset = _extractTime(sunResp.data['sunset'] as String?);

      // 月出月落月相（moonPhase 为数组）
      final moonResp = await _dio.get(
        'https://devapi.qweather.com/v7/astronomy/moon',
        queryParameters: {'location': id, 'date': today, 'key': _qweatherKey},
        options: _qOptions,
      );
      final moonrise = _extractTime(moonResp.data['moonrise'] as String?);
      final moonset = _extractTime(moonResp.data['moonset'] as String?);
      final phaseList = (moonResp.data['moonPhase'] as List?) ?? [];
      final moonPhase = phaseList.isNotEmpty
          ? (phaseList.first['name'] as String? ?? '')
          : '';

      final parts = <String>['日出：$sunrise 日落：$sunset'];
      if (moonrise != null && moonrise.isNotEmpty) {
        parts.add('月出：$moonrise 月落：$moonset');
      }
      if (moonPhase.isNotEmpty) parts.add('月相：$moonPhase');
      return parts.join('，');
    } on Object {
      return null;
    }
  }

  /// 从 ISO 日期时间字符串中提取 HH:mm 时间，无效时返回 null。
  static String? _extractTime(String? iso) {
    if (iso == null || iso.isEmpty) return null;
    if (iso.length >= 16) return iso.substring(11, 16);
    return iso;
  }

  /// 当天日期 YYYYMMDD（QWeather 天文接口要求）。
  static String _todayStr() {
    final now = DateTime.now();
    return '${now.year}'
        '${now.month.toString().padLeft(2, '0')}'
        '${now.day.toString().padLeft(2, '0')}';
  }

  // ── Open-Meteo（备用降级） ──

  Future<String> _openMeteoQuery(String city) async {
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
