import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/utils/exit_double_back_guard.dart';
import 'package:nebula_flutter/core/widgets/operation_loading.dart';
import 'package:nebula_flutter/router/root_back_handler.dart';

/// [handleRootBack] 的单元测试：验证 loading 关闭 / 二次返回退出守卫，
/// 以及守卫实例经由 [exitDoubleBackGuardProvider] 在单个 container 内共享。
///
/// 不依赖任何 Widget，直接驱动纯逻辑路径。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const systemChannel = MethodChannel('flutter/platform', JSONMethodCodec());
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  String? lastSystemPop;
  bool? lastHandlesBack;

  setUp(() {
    lastSystemPop = null;
    lastHandlesBack = null;
    // setFrameworkHandlesBack 仅 Android 平台会真正下发 channel，测试宿主是
    // macOS，故覆写为 android 以触发真实调用路径。
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    messenger.setMockMethodCallHandler(systemChannel, (call) async {
      if (call.method == 'SystemNavigator.pop') lastSystemPop = 'invoked';
      if (call.method == 'SystemNavigator.setFrameworkHandlesBack') {
        // SDK 直接传 bool（非 map）。
        lastHandlesBack = call.arguments as bool;
      }
      return null;
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(systemChannel, null);
    debugDefaultTargetPlatformOverride = null;
  });

  test('loading 激活 -> 关闭 loading 且不退出', () async {
    final container = ProviderContainer();
    container.read(operationNotifierProvider.notifier).start('处理中');
    expect(container.read(operationNotifierProvider).isActive, isTrue);

    final handled = await handleRootBack(container);

    expect(handled, isTrue);
    expect(container.read(operationNotifierProvider).isActive, isFalse,
        reason: 'loading 应被关闭');
    expect(lastSystemPop, isNull, reason: 'loading 态下不应真正退出');
  });

  test('首次返回 -> 提示且不退出', () async {
    final container = ProviderContainer();

    final handled = await handleRootBack(container);

    expect(handled, isTrue);
    expect(lastSystemPop, isNull, reason: '首次返回不应退出');
  });

  test('窗口期内二次返回 -> 真正退出', () async {
    final container = ProviderContainer();

    await handleRootBack(container); // 首次：提示
    await handleRootBack(container); // 二次（2s 内）：退出

    expect(lastSystemPop, equals('invoked'));
  });

  test('超过窗口期后再次返回 -> 视为首次，不退出', () async {
    // 注入可控时钟，模拟两次返回间隔 > 2s。
    var now = DateTime(2026, 1, 1, 0, 0, 0);
    DateTime clock() => now;
    final container = ProviderContainer(
      overrides: [
        exitDoubleBackGuardProvider
            .overrideWithValue(ExitDoubleBackGuard(clock: clock)),
      ],
    );

    await handleRootBack(container); // 首次：提示
    now = now.add(const Duration(seconds: 3)); // 越过 timeout
    await handleRootBack(container); // 应被当作首次 -> 不退出

    expect(lastSystemPop, isNull);
  });

  test('forceFrameworkHandlesBack 恒置 true（覆盖根路由误报的 false）', () {
    // 模拟 GoRouter 嵌套 Navigator 聚合出的根路由误报值 canHandlePop:false。
    final result =
        forceFrameworkHandlesBack(const NavigationNotification(canHandlePop: false));

    expect(result, isTrue, reason: '应截断冒泡');
    expect(lastHandlesBack, isTrue,
        reason: '即便传入 false，也必须强制 framework 接管返回，'
            '否则抽屉/弹窗展开时系统会直接 finish Activity');
  });
}
