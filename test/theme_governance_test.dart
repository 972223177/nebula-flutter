import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 主题治理门禁：把两条已经手工扫过一遍的架构决策固化成 CI 可执行的断言，
/// 防止后续提交悄悄回退（新增硬编码品牌色 / 新增装饰性光晕）。
///
/// 为什么用「源码扫描」而不是像素测试：这两条约束是**写代码时**的边界
/// （取色点必须走令牌层、光晕只能出现在 3 个交互锚点上），像素 diff 无法区分
/// 「同一个光晕位置变了」和「又多了一个光晕」。
void main() {
  /// 只扫业务与组件代码，跳过主题令牌层自身与 protoc 产物。
  List<File> dartSources() {
    final root = Directory('lib');
    return root
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .where((f) => !f.path.contains('lib/generated/'))
        .where((f) => !f.path.startsWith('lib/core/theme/'))
        .toList();
  }

  group('主题治理 · 取色必须走令牌层', () {
    test('非主题层 不应 直接引用品牌色常量 AppColors.seed / seedDeep / aurora', () {
      // AppColors.background / transparent 属语义色（无品牌倾向），允许；
      // 品牌色族一律经 ColorScheme / AuroraColors 扩展取用。
      final banned = <String>[
        'AppColors.seed,',
        'AppColors.seed)',
        'AppColors.seed;',
        'AppColors.seedDeep',
        'AppColors.aurora,',
        'AppColors.aurora)',
        'AppColors.aurora;',
        'AppColors.onAurora',
      ];
      // 白名单：启动链是**品牌锚点**（不跟随调色板，见 AppColors.background
      // 与 app_shell 注释），其 glyph 固定用品牌 seed / aurora 是刻意设计。
      const allowed = <String>{'lib/app/app_shell.dart'};
      final offenders = <String>[];
      for (final file in dartSources()) {
        if (allowed.contains(file.path)) continue;
        final code = file
            .readAsLinesSync()
            // 去掉行注释/文档注释，避免把说明文字算成违规。
            .map((l) {
              final idx = l.indexOf('//');
              return idx >= 0 ? l.substring(0, idx) : l;
            })
            .join('\n');
        for (final token in banned) {
          if (code.contains(token)) offenders.add('${file.path}: $token');
        }
      }
      expect(offenders, isEmpty, reason: offenders.join('\n'));
    });
  });

  group('主题治理 · 光晕预算', () {
    test('elevationTokens.glow/auroraGlow 消费点 应 不超过 3 处', () {
      final sites = <String>[];
      for (final file in dartSources()) {
        final code = file.readAsStringSync();
        final hits = RegExp(
          r'elevationTokens\.(glow|auroraGlow)\(',
        ).allMatches(code).length;
        for (var i = 0; i < hits; i++) {
          sites.add(file.path);
        }
      }
      // 预算 3：发送 CTA / 主 CTA / 底部 AI 入口。新增光晕须先显式提高预算
      // 并说明为什么它承担交互层级而非装饰。
      expect(sites.length, lessThanOrEqualTo(3), reason: sites.join('\n'));
      expect(sites.length, greaterThanOrEqualTo(1));
    });

    test('删除的 AppGlow / AuroraGradient 不应 被重新引入', () {
      // 白名单：启动链是**品牌锚点**（不跟随调色板，见 AppColors.background
      // 与 app_shell 注释），其 glyph 固定用品牌 seed / aurora 是刻意设计。
      const allowed = <String>{'lib/app/app_shell.dart'};
      final offenders = <String>[];
      for (final file in dartSources()) {
        if (allowed.contains(file.path)) continue;
        final code = file.readAsStringSync();
        if (code.contains('AppGlow(') ||
            code.contains('AuroraGradient(') ||
            code.contains('widgets/app_glow.dart')) {
          offenders.add(file.path);
        }
      }
      expect(offenders, isEmpty, reason: offenders.join('\n'));
    });
  });
}
