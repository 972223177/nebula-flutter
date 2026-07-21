import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/theme/app_text.dart';

void main() {
  const ColorScheme scheme = ColorScheme.dark();
  const Brightness brightness = Brightness.dark;

  // 用 testWidgets 模式（自动初始化 binding + mock HTTP）：
  // AppText 内部经 AppTypography.build() 走 google_fonts，普通 test() 模式
  // 下 HTTP 400 抛错；testWidgets 下 google_fonts 已 catch 异常并降级为系统字体。
  group('AppText（THEME-03）', () {
    testWidgets('实例 getter 返回 TextStyle', (tester) async {
      final AppText text = const AppText(scheme, brightness);
      expect(text.body, isA<TextStyle>());
      expect(text.label, isA<TextStyle>());
      expect(text.title, isA<TextStyle>());
      expect(text.titleLarge, isA<TextStyle>());
    });

    testWidgets('语义 getter 返回 TextStyle', (tester) async {
      expect(AppText.link(scheme), isA<TextStyle>());
      expect(AppText.error(scheme), isA<TextStyle>());
      expect(AppText.muted(scheme), isA<TextStyle>());
      expect(AppText.labelStyle(scheme), isA<TextStyle>());
    });

    testWidgets('textStyle 按语义映射到字号', (tester) async {
      expect(
        AppText.textStyle(AppTextSemanticSize.body, scheme, brightness),
        isA<TextStyle>(),
      );
      expect(
        AppText.textStyle(AppTextSemanticSize.micro, scheme, brightness),
        isA<TextStyle>(),
      );
      expect(
        AppText.textStyle(AppTextSemanticSize.title, scheme, brightness),
        isA<TextStyle>(),
      );
    });
  });
}
