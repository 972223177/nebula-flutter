import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/theme/app_opacity.dart';

void main() {
  test('AppOpacity 全程可视化令牌', () {
    expect(AppOpacity.hover, 0.08);
    expect(AppOpacity.pressed, 0.12);
    expect(AppOpacity.disabled, 0.38);
    expect(AppOpacity.drawerScrim, 0.5);
    expect(AppOpacity.focus, 0.12);
    expect(AppOpacity.surfaceScrim, 0.4);
  });
}
