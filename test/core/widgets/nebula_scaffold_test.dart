import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/theme/app_theme.dart';
import 'package:nebula_flutter/core/widgets/nebula_scaffold.dart';

Widget _wrap(Widget child, {ThemeMode themeMode = ThemeMode.dark}) {
  return MaterialApp(
    theme: AppTheme.light,
    darkTheme: AppTheme.dark,
    themeMode: themeMode,
    home: child,
  );
}

/// 设置 mock platform 并在测试 body 结束时强制还原
///（不能用 addTearDown——`debugAssertAllFoundationVarsUnset` 在每个
/// pumpWidget 之后立即检查，早于 addTearDown 回调）。
void _withPlatform(TargetPlatform platform, void Function() body) {
  debugDefaultTargetPlatformOverride = platform;
  try {
    body();
  } finally {
    debugDefaultTargetPlatformOverride = null;
  }
}

void main() {
  group('NebulaScaffold 暗色透传（默认走移动端）', () {
    testWidgets('dark mode 应启用 extendBodyBehindAppBar + extendBody', (
      tester,
    ) async {
      _withPlatform(TargetPlatform.android, () async {
        await tester.pumpWidget(
          _wrap(
            const NebulaScaffold(body: Center(child: Text('内容'))),
            themeMode: ThemeMode.dark,
          ),
        );

        final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
        expect(scaffold.extendBody, isTrue);
        expect(scaffold.extendBodyBehindAppBar, isTrue);
      });
    });

    testWidgets('light mode 应 关闭 extendBody / extendBodyBehindAppBar', (
      tester,
    ) async {
      _withPlatform(TargetPlatform.android, () async {
        await tester.pumpWidget(
          _wrap(
            const NebulaScaffold(body: Center(child: Text('内容'))),
            themeMode: ThemeMode.light,
          ),
        );

        final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
        expect(scaffold.extendBody, isFalse);
        expect(scaffold.extendBodyBehindAppBar, isFalse);
      });
    });

    testWidgets('应透传 drawer / onDrawerChanged / scaffoldKey', (tester) async {
      _withPlatform(TargetPlatform.android, () async {
        final key = GlobalKey<ScaffoldState>();

        await tester.pumpWidget(
          _wrap(
            NebulaScaffold(
              scaffoldKey: key,
              drawer: const Drawer(child: Text('抽屉')),
              onDrawerChanged: (_) {},
              body: const Center(child: Text('内容')),
            ),
            themeMode: ThemeMode.dark,
          ),
        );

        final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
        expect(scaffold.key, key);
        expect(scaffold.drawer, isNotNull);
        expect(scaffold.onDrawerChanged, isNotNull);
      });
    });

    testWidgets('dark + 移动端：AppBar 应自动注入 1px 极光 hairline', (tester) async {
      _withPlatform(TargetPlatform.android, () async {
        await tester.pumpWidget(
          _wrap(
            NebulaScaffold(
              appBar: AppBar(title: const Text('标题')),
              body: const Center(child: Text('内容')),
            ),
            themeMode: ThemeMode.dark,
          ),
        );

        // 验证 _AppBarWithHairline 渲染了 1px hairline（位于 Stack 内的
        // SizedBox(height: 1) + DecoratedBox + auroraGradient）。
        expect(
          find.byWidgetPredicate((w) => w is SizedBox && w.height == 1),
          findsWidgets,
          reason: '_AppBarWithHairline 应在 Stack 内放置 1px hairline SizedBox',
        );
        // 验证 auroraGradient 极光色出现至少一次（Stack hairline 的装饰）。
        expect(
          find.byWidgetPredicate(
            (w) =>
                w is DecoratedBox &&
                w.decoration is BoxDecoration &&
                (w.decoration as BoxDecoration).gradient is LinearGradient &&
                ((w.decoration as BoxDecoration).gradient as LinearGradient)
                    .colors
                    .any((c) => c == const Color(0xFF5B5BD6)),
          ),
          findsWidgets,
          reason: 'auroraGradient 极光色 (5B5BD6) 至少出现一次',
        );
      });
    });

    testWidgets('不接管任何返回 / 路由行为（NebulaScaffold 自身结构纯净）', (tester) async {
      _withPlatform(TargetPlatform.android, () async {
        await tester.pumpWidget(
          _wrap(
            const NebulaScaffold(body: Center(child: Text('内容'))),
            themeMode: ThemeMode.dark,
          ),
        );

        final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
        expect(scaffold.floatingActionButton, isNull);
        // NebulaScaffold 不应额外自建 Navigator（本组件仅是 Scaffold 薄封装，
        // 仅 MaterialApp 提供的 1 个 Navigator 存在）。
        expect(find.byType(Navigator), findsOneWidget);
      });
    });
  });

  group('NebulaScaffold 桌面端分支', () {
    testWidgets('macOS 桌面端 应 关闭 extendBody（避免大窗口 BackdropFilter 开销）', (
      tester,
    ) async {
      _withPlatform(TargetPlatform.macOS, () async {
        await tester.pumpWidget(
          _wrap(
            const NebulaScaffold(body: Center(child: Text('内容'))),
            themeMode: ThemeMode.dark,
          ),
        );

        final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
        expect(
          scaffold.extendBody,
          isFalse,
          reason: '桌面端默认关闭 extendBody 避免 BackdropFilter 开销',
        );
        expect(scaffold.extendBodyBehindAppBar, isFalse);
      });
    });

    testWidgets('macOS 桌面端 应 不给 AppBar 注入 hairline', (tester) async {
      _withPlatform(TargetPlatform.macOS, () async {
        await tester.pumpWidget(
          _wrap(
            NebulaScaffold(
              appBar: AppBar(title: const Text('标题')),
              body: const Center(child: Text('内容')),
            ),
            themeMode: ThemeMode.dark,
          ),
        );

        final appBar = tester
            .widgetList<AppBar>(find.byType(AppBar))
            .where((a) => a.title is Text)
            .first;
        expect(appBar.bottom, isNull, reason: '桌面端不强制 hairline，避免合成层浪费');
      });
    });

    testWidgets('Windows 桌面端 应 同样关闭 extendBody', (tester) async {
      _withPlatform(TargetPlatform.windows, () async {
        await tester.pumpWidget(
          _wrap(
            const NebulaScaffold(body: Center(child: Text('内容'))),
            themeMode: ThemeMode.dark,
          ),
        );

        final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
        expect(scaffold.extendBody, isFalse);
      });
    });

    testWidgets('Linux 桌面端 应 同样关闭 extendBody', (tester) async {
      _withPlatform(TargetPlatform.linux, () async {
        await tester.pumpWidget(
          _wrap(
            const NebulaScaffold(body: Center(child: Text('内容'))),
            themeMode: ThemeMode.dark,
          ),
        );

        final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
        expect(scaffold.extendBody, isFalse);
      });
    });
  });
}
