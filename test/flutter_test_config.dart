import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Flutter 测试全局入口（`flutter test` 自动加载本文件）。
///
/// 背景：Flutter 3.50 起，引擎在加载字体后会投递 `fontsChange` 系统消息，
/// `PaintingBinding` 收到后调度 `RelayoutWhenSystemFontsChangeMixin` 的帧回调；
/// 该回调若在 widget tree 销毁后才执行，测试框架会报
/// `An animation is still running even after the widget tree was disposed`。
/// 本项目 `AppTheme` 在测试中经 google_fonts 异步加载字体，因此**每个测试文件
/// 的首个用主题用例**都会命中该误报（与本仓库业务代码无关，3.50 之前不报）。
///
/// 处理：测试环境吞掉 `SystemChannels.system` 的字体变更消息。生产代码不变。
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  // 直接覆盖（而非 mock）默认 messenger 上的 system 通道处理器：PaintingBinding
  // 在 initInstances 注册的字体变更处理器会被替换掉，测试期不再调度重排回调。
  binding.defaultBinaryMessenger.setMessageHandler(
    SystemChannels.system.name,
    (ByteData? message) async => null,
  );
  await testMain();
}
