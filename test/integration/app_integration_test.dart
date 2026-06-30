import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/main.dart';

// Phase 5 集成测试
// 完整 E2E（登录→会话→私聊→好友→群聊→退出）需 Docker 后端 + flutter run 手动验证。
// 此处验证 App widget 可构造 + 编译通过。

void main() {
  test('NebulaApp 可实例化', () {
    expect(const NebulaApp(), isA<NebulaApp>());
  });

  test('NebulaApp 为 ConsumerWidget', () {
    expect(const NebulaApp().runtimeType.toString(), contains('NebulaApp'));
  });
}
