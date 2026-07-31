import 'package:nebula_flutter/features/ai_assistant/data/models/weather_intent.dart';

/// 输入验证与过滤服务。
class InputSanitizer {
  static const int kMaxLength = 4000;
  static final _zeroWidth = RegExp(r'[\u200B-\u200F\uFEFF\u00AD\u2060]');
  static final _control = RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]');

  /// 注入标记正则：Llama 全家族 chat-template 关键字 + 大小写不敏感。
  ///
  /// ## 为什么覆盖这么多 token
  ///
  /// 如果用户输入原样包含这些标记，模型（Llama2/3 系列使用 raw text completion
  /// 或简单 chat template）会误识别为系统控制 token，导致 prompt injection。
  ///
  /// ### Llama2
  /// - `[INST]` / `[/INST]`：chat 边界
  /// - `<<SYS>>` / `<</SYS>>`：system prompt 包装
  ///
  /// ### Llama3 / 3.1 / 3.2
  /// - `<|begin_of_text|>` / `<|end_of_text|>`：文本起止
  /// - `<|start_header_id|>` / `<|end_header_id|>`：角色段起止
  /// - `<|eot_id|>`：turn 结束
  /// - `<|reserved_special_token*|>`：预留扩展
  ///
  /// ## 大小写不敏感
  /// 部分 Llama 实现对大小写不敏感（如 early 版本的 Llama.cpp），用户输入
  /// `[inst]` / `<|Begin_Of_Text|>` 同样能触发误识别。
  static final _injection = RegExp(
    [
      // Llama2
      r'\[/?INST\]',
      r'<</?SYS>>',
      // Llama3
      r'<\|begin_of_text\|>',
      r'<\|end_of_text\|>',
      r'<\|start_header_id\|>',
      r'<\|end_header_id\|>',
      r'<\|eot_id\|>',
      r'<\|reserved_special_token\w*\|>',
    ].join('|'),
    caseSensitive: false,
  );

  /// 时间词黑名单（不应被当作"城市"）
  static const _timeWords = {
    '今天', '明天', '后天', '大后天', '昨天', '前天',
    '今儿', '明儿', '昨', '日', '夜', '晚',
    '白天', '夜里', '中午', '下午', '上午', '凌晨',
    '最近', '现在', '这', '那',
    '周一', '周二', '周三', '周四', '周五', '周六', '周日', '周末',
    '礼拜一', '礼拜二', '礼拜三', '礼拜四', '礼拜五', '礼拜六', '礼拜天',
  };

  /// 直辖市与省份名（不应被误命中为城市 — 它们通常是行政区域而非具体天气查询目标）
  static const _regionsToSkip = {
    '中国', '日本', '韩国', '美国', '英国', '法国', '德国',
  };

  /// 内置主要城市列表（用于本地精确匹配，扩展场景可调用在线地理编码 API）
  static const _knownCities = [
    '北京', '上海', '深圳', '广州', '杭州', '成都', '武汉', '南京', '重庆',
    '天津', '西安', '苏州', '长沙', '郑州', '青岛', '大连', '厦门', '福州',
    '合肥', '南宁', '昆明', '贵阳', '太原', '石家庄', '哈尔滨', '长春',
    '沈阳', '济南', '南昌', '乌鲁木齐', '呼和浩特', '银川', '西宁', '兰州',
    '拉萨', '海口',
  ];

  static const _weatherKeywords = [
    '天气', '下雨', '下雪', '刮风', '气温', '温度', '几度',
    '热不热', '冷不冷', '穿什么', '带伞', '雾霾',
  ];

  /// 输入校验 + 净化。失败抛出 [InputRejectedException]。
  String validate(String text) {
    if (text.isEmpty) throw const InputRejectedException('消息不能为空');
    final cleaned = text
        .replaceAll(_injection, '')
        .replaceAll(_zeroWidth, '')
        .replaceAll(_control, '')
        .replaceAll(RegExp(r'\n{4,}'), '\n\n\n');
    if (cleaned.trim().isEmpty) throw const InputRejectedException('消息不能为纯空白');
    return cleaned.length > kMaxLength
        ? cleaned.substring(0, kMaxLength)
        : cleaned;
  }

  /// 解析天气查询意图（Layer 1: 正则 + 黑名单）。
  ///
  /// 当前简单实现：仅识别内置城市列表 + 排除时间词。
  /// 未来可由 [LlmWeatherIntentParser] 替换实现多实体拆解。
  WeatherIntent parseWeatherIntent(String text) {
    // 排除"心情+天气"这种情绪化用法
    if (text.contains('心情') && text.contains('天气')) {
      return const UnknownWeatherIntent();
    }
    if (!_weatherKeywords.any(text.contains)) {
      return const UnknownWeatherIntent();
    }

    // 找城市（黑名单优先剔除）
    final city = _extractCity(text);
    final when = _extractWhen(text);

    return city.isNotEmpty
        ? ResolvedWeatherIntent(city: city, when: when)
        : WeatherIntentWithoutCity(when: when);
  }

  /// 兼容旧 API（保持向后兼容，返回 String）。
  @Deprecated('Use parseWeatherIntent instead')
  bool isWeatherQuery(String text) =>
      parseWeatherIntent(text).isWeatherQuery;

  /// 兼容旧 API。
  @Deprecated('Use parseWeatherIntent.city instead')
  String extractCity(String text) {
    final intent = parseWeatherIntent(text);
    return intent is ResolvedWeatherIntent ? intent.city : '';
  }

  /// 提取时间描述（最基础版）。
  ///
  /// 优先匹配具体日期（YYYY-MM-DD），其次匹配相对时间词。
  static String _extractWhen(String text) {
    // ISO 日期（如 "2026-07-13"）
    final dateMatch = RegExp(r'\d{4}-\d{1,2}-\d{1,2}').firstMatch(text);
    if (dateMatch != null) return dateMatch.group(0)!;

    // 相对时间词（按优先级匹配）
    if (text.contains('后天')) return '后天';
    if (text.contains('明天') || text.contains('明日') || text.contains('明儿')) {
      return '明天';
    }
    if (text.contains('今天') ||
        text.contains('今日') ||
        text.contains('今儿')) {
      return '今天';
    }
    return '今天';
  }

  /// 提取城市名。
  ///
  /// 策略：
  /// 1. 检查白名单 [_knownCities]，命中即返回（避免误命中）
  /// 2. 否则尝试正则匹配 "XX市/XX天气" 模式
  /// 3. 但首先用 [_timeWords] + [_regionsToSkip] 黑名单过滤候选
  /// 4. 一切失败 → 返回 ''（触发 LLM 推理兜底，绝不返回错误城市）
  static String _extractCity(String text) {
    // 1. 白名单优先（最可靠）
    for (final city in _knownCities) {
      if (text.contains(city)) return city;
    }

    // 2. 正则匹配 "XX市" / "XX天气"
    final m = RegExp(r'([\u4e00-\u9fff]{2,4})(?:市|的天气|天气)').firstMatch(text);

    if (m != null) {
      final candidate = m.group(1)!;
      // 黑名单过滤（substring 检查以防贪婪匹配粘连时间词）：
      // "中国今天天气" → candidate="中国今天"，含"今天"→ 拒绝
      if (_timeWords.any(candidate.contains) ||
          _regionsToSkip.any(candidate.contains)) {
        return '';
      }
      return candidate;
    }

    // 3. 没有命中 → 返回空（不返回"今天"等错误城市）
    return '';
  }
}

/// 输入被拒绝异常。
class InputRejectedException implements Exception {
  final String message;
  const InputRejectedException(this.message);

  @override
  String toString() => message;
}
