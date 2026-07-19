import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/theme/app_theme.dart';
import 'package:nebula_flutter/core/widgets/nebula_scaffold.dart';

/// `SystemNavigator.setFrameworkHandlesBack` 走 `SystemChannels.platform`
/// 平台通道。本测试用 [TestDefaultBinaryMessenger] 注册该方法的 mock，
/// 捕获其 boolean 参数，验证 13-03.1 的「sync 接线」是否正确。
///
/// **重要边界（false confidence）**：此单测只验证「sync 逻辑接线」是否正确，
/// 不验证框架级 predictive back 真实行为（GoRouter 嵌套 Navigator 是否下钻
/// drawer entry 需真机/模拟器，见 13-CONTEXT.md D-13-02 / 记忆 69724329）。
class _SetFrameworkHandlesBackRecorder {
  final List<bool> calls = [];

  void install() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) {
      if (call.method == 'SystemNavigator.setFrameworkHandlesBack') {
        calls.add(call.arguments as bool);
        return Future<bool>.value(true);
      }
      return Future<bool>.value(false);
    });
  }

  void reset() => calls.clear();
}

Widget _wrap(Widget child, {ThemeMode themeMode = ThemeMode.dark}) {
  return MaterialApp(
    theme: AppTheme.light,
    darkTheme: AppTheme.dark,
    themeMode: themeMode,
    home: child,
  );
}

void _withPlatform(TargetPlatform platform, void Function() body) {
  debugDefaultTargetPlatformOverride = platform;
  try {
    body();
  } finally {
    debugDefaultTargetPlatformOverride = null;
  }
}

void main() {
  late _SetFrameworkHandlesBackRecorder recorder;

  setUp(() {
    recorder = _SetFrameworkHandlesBackRecorder();
    recorder.install();
  });

  group('NebulaScaffold.syncFrameworkBackOnDrawer', () {
    testWidgets(
      '默认 false 不应调用 setFrameworkHandlesBack',
      (tester) async {
        _withPlatform(TargetPlatform.android, () async {
          var userCallbackCalled = false;

          await tester.pumpWidget(
            _wrap(
              NebulaScaffold(
                drawer: const Drawer(child: Text('抽屉')),
                onDrawerChanged: (_) => userCallbackCalled = true,
                body: const Center(child: Text('内容')),
              ),
              themeMode: ThemeMode.dark,
            ),
          );

          // 模拟抽屉开合（直接调用 Scaffold 透传的 onDrawerChanged）。
          final scaffold = tester.widget<Scaffold>(
            find.descendant(
              of: find.byType(NebulaScaffold, skipOffstage: false),
              matching: find.byType(Scaffold, skipOffstage: false),
              // 首页 route 在 push 子 route 后变为 offstage；默认 skipOffstage
              // true 会跳过它导致命中 0。关 false 后才能取到首页 Scaffold。
              skipOffstage: false,
            ),
          );
          scaffold.onDrawerChanged?.call(true);
          expect(userCallbackCalled, isTrue,
              reason: '默认 false 时用户回调仍应被透传调用');

          expect(
            recorder.calls,
            isEmpty,
            reason: '默认 false：不应联动 setFrameworkHandlesBack（行为不变）',
          );
        });
      },
    );

    testWidgets(
      '开启时 打开应调用 setFrameworkHandlesBack(true) 且先调用户回调',
      (tester) async {
        _withPlatform(TargetPlatform.android, () async {
          var userCallbackCalled = false;
          var userCallbackArg = false;

          await tester.pumpWidget(
            _wrap(
              NebulaScaffold(
                syncFrameworkBackOnDrawer: true,
                drawer: const Drawer(child: Text('抽屉')),
                onDrawerChanged: (open) {
                  userCallbackCalled = true;
                  userCallbackArg = open;
                },
                body: const Center(child: Text('内容')),
              ),
              themeMode: ThemeMode.dark,
            ),
          );

          recorder.reset();
          final scaffold = tester.widget<Scaffold>(
            find.descendant(
              of: find.byType(NebulaScaffold, skipOffstage: false),
              matching: find.byType(Scaffold, skipOffstage: false),
              // 首页 route 在 push 子 route 后变为 offstage；默认 skipOffstage
              // true 会跳过它导致命中 0。关 false 后才能取到首页 Scaffold。
              skipOffstage: false,
            ),
          );
          scaffold.onDrawerChanged?.call(true);

          expect(userCallbackCalled, isTrue,
              reason: '开启时仍应先调用用户回调');
          expect(userCallbackArg, isTrue, reason: '用户回调应收到 open=true');

          expect(
            recorder.calls,
            [true],
            reason: '打开抽屉 → setFrameworkHandlesBack(true)',
          );
        });
      },
    );

    testWidgets(
      '开启时 关闭应调用 setFrameworkHandlesBack(canPop())',
      (tester) async {
        _withPlatform(TargetPlatform.android, () async {
          await tester.pumpWidget(
            _wrap(
              NebulaScaffold(
                syncFrameworkBackOnDrawer: true,
                drawer: const Drawer(child: Text('抽屉')),
                body: const Center(child: Text('内容')),
              ),
              themeMode: ThemeMode.dark,
            ),
          );

          recorder.reset();
          final scaffold = tester.widget<Scaffold>(
            find.descendant(
              of: find.byType(NebulaScaffold, skipOffstage: false),
              matching: find.byType(Scaffold, skipOffstage: false),
              // 首页 route 在 push 子 route 后变为 offstage；默认 skipOffstage
              // true 会跳过它导致命中 0。关 false 后才能取到首页 Scaffold。
              skipOffstage: false,
            ),
          );

          // 根路由树中无可 pop 的 route → Navigator.canPop() == false。
          scaffold.onDrawerChanged?.call(false);

          expect(
            recorder.calls,
            [false],
            reason: '关闭抽屉 → setFrameworkHandlesBack(Navigator.canPop())=false',
          );
        });
      },
    );

    testWidgets(
      '开启时 开→关 应依次调用 true 再 canPop()（栈顶有可 pop route 时关=true）',
      (tester) async {
        _withPlatform(TargetPlatform.android, () async {
          await tester.pumpWidget(
            _wrap(
              NebulaScaffold(
                syncFrameworkBackOnDrawer: true,
                drawer: const Drawer(child: Text('抽屉')),
                // 通过 Builder 拿到 Navigator，先 push 一个可 pop 的 route，
                // 使关闭抽屉时 Navigator.canPop() == true。
                body: Builder(
                  builder: (context) => Center(
                    child: ElevatedButton(
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const Scaffold(body: Text('子页')),
                          ),
                        );
                      },
                      child: const Text('打开子页'),
                    ),
                  ),
                ),
              ),
              themeMode: ThemeMode.dark,
            ),
          );

          // push 一个子 route，使 Navigator.canPop() 变为 true（仅一次，
          // 避免二次 pumpWidget 重建整树后按钮离线导致 find 失败）。
          await tester.tap(find.text('打开子页'));
          await tester.pumpAndSettle();

          recorder.reset();
          final scaffold = tester.widget<Scaffold>(
            find.descendant(
              of: find.byType(NebulaScaffold, skipOffstage: false),
              matching: find.byType(Scaffold, skipOffstage: false),
              // 首页 route 在 push 子 route 后变为 offstage；默认 skipOffstage
              // true 会跳过它导致命中 0。关 false 后才能取到首页 Scaffold。
              skipOffstage: false,
            ),
          );

          // 打开抽屉 → true
          scaffold.onDrawerChanged?.call(true);
          // 关闭抽屉 → 当前 Navigator 栈顶仍可 pop 子 route → canPop()=true。
          scaffold.onDrawerChanged?.call(false);

          expect(
            recorder.calls,
            [true, true],
            reason: '开→true，关→canPop()=true（栈顶有可 pop route）',
          );
        });
      },
    );
  });
}
