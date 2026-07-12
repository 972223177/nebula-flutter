/// 输入验证与过滤服务。
class InputSanitizer {
  static const int kMaxLength = 4000;
  static final _zeroWidth = RegExp(r'[\u200B-\u200F\uFEFF\u00AD\u2060]');
  static final _control = RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]');
  static final _injection = RegExp(r'\[INST\]|\[/INST\]|<<SYS>>|<</SYS>>');
  static const _weatherKw = [
    '天气', '下雨', '下雪', '刮风', '气温', '温度', '几度',
    '热不热', '冷不冷', '穿什么', '带伞', '雾霾',
  ];

  /// 输入校验 + 净化。失败抛出 [InputRejectedException]。
  String validate(String text) {
    if (text.isEmpty) throw const InputRejectedException('消息不能为空');
    var s = text
        .replaceAll(_injection, '')
        .replaceAll(_zeroWidth, '')
        .replaceAll(_control, '');
    s = s.replaceAll(RegExp(r'\n{4,}'), '\n\n\n');
    if (s.trim().isEmpty) throw const InputRejectedException('消息不能为纯空白');
    if (s.length > kMaxLength) s = s.substring(0, kMaxLength);
    return s;
  }

  /// 是否为天气查询。
  bool isWeatherQuery(String text) {
    // 排除明显不是天气查询的句子
    if (text.contains('心情') && text.contains('天气')) return false;
    return _weatherKw.any((kw) => text.contains(kw));
  }

  /// 从文本中提取城市名，未提取到返回空字符串。
  String extractCity(String text) {
    const known = [
      '北京', '上海', '深圳', '广州', '杭州', '成都', '武汉', '南京', '重庆',
      '天津', '西安', '苏州', '长沙', '郑州', '青岛', '大连', '厦门', '福州',
      '合肥', '南宁', '昆明', '贵阳', '太原', '石家庄', '哈尔滨', '长春',
      '沈阳', '济南', '南昌', '乌鲁木齐', '呼和浩特', '银川', '西宁', '兰州',
      '拉萨', '海口',
    ];
    for (final city in known) {
      if (text.contains(city)) return city;
    }
    // 尝试匹配 "XX市" 或 "XX天气" 模式
    final m = RegExp(r'([\u4e00-\u9fff]{2,4})(?:市|的天气|天气)').firstMatch(text);
    return m?.group(1) ?? '';
  }
}

/// 输入被拒绝异常。
class InputRejectedException implements Exception {
  final String message;
  const InputRejectedException(this.message);

  @override
  String toString() => message;
}
