import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/theme/app_shape.dart';
import 'package:nebula_flutter/core/theme/app_spacing.dart';

void main() {
  test('AppShape 语义圆角映射到 AppSpacing 数值', () {
    expect(AppShape.small, 8);
    expect(AppShape.medium, 12);
    expect(AppShape.large, 16);
    expect(AppShape.dialog, 28);
    expect(AppShape.sheet, 28);
    expect(AppShape.drawer, 28);
    expect(AppShape.tabPill, AppSpacing.radiusFull);
  });
}
