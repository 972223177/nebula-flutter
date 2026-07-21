import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/theme/app_icon_size.dart';

void main() {
  test('AppIconSize 阶梯与语义映射', () {
    expect(AppIconSize.xxs, 12);
    expect(AppIconSize.md, 24);
    expect(AppIconSize.lg, 28);
    expect(AppIconSize.xl, 32);
    expect(AppIconSize.fromSemantic(AppIconSemanticSize.micro), 12);
    expect(AppIconSize.fromSemantic(AppIconSemanticSize.small), 20);
    expect(AppIconSize.fromSemantic(AppIconSemanticSize.medium), 24);
    expect(AppIconSize.fromSemantic(AppIconSemanticSize.large), 28);
  });
}
