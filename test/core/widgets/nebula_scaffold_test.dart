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

/// 找指定 opacity 的首个 [Opacity] widget；找不到返回 null。
///（Opacity 构造有 assert 限制 opacity ∈ [0,1]，不能用 `-1` 当 fallback）
Opacity? _findOpacityByValue(WidgetTester tester, double value) {
  for (final o in tester.widgetList<Opacity>(find.byType(Opacity))) {
    if (o.opacity == value) return o;
  }
  return null;
}

void main() {
  group('NebulaScaffold 暗色透传（默认走移动端）', () {
    testWidgets('dark mode 默认不扩展 body 到 AppBar/BottomNav', (
      tester,
    ) async {
      // v1.2 修复：body 侵入 AppBar/BottomNav 视觉区有损，默认关闭。
      // 保持 NebulaBackground 仅贯通 body 区，AppBar/BottomNav 各自背景。
      _withPlatform(TargetPlatform.android, () async {
        await tester.pumpWidget(
          _wrap(
            const NebulaScaffold(body: Center(child: Text('内容'))),
            themeMode: ThemeMode.dark,
          ),
        );

        final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
        expect(scaffold.extendBody, isFalse);
        expect(scaffold.extendBodyBehindAppBar, isFalse);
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

    testWidgets(
      'dark + 移动端：AppBar 应注入 1px 弱化色 hairline（plan 1c 颜色策略）',
      (tester) async {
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
          // SizedBox(height: 1) + ColoredBox，**弱化色** outlineVariant）。
          final sizedBox = tester
              .widgetList<SizedBox>(find.byType(SizedBox))
              .where((s) => s.height == 1);
          expect(sizedBox, isNotEmpty, reason: 'hairline 1px SizedBox 应存在');

          // 验证 hairline 颜色 = outlineVariant @ 0.3 alpha（plan 1c：
          // 退化为低调背景边界，避免与列表 separator 极光色冲突）。
          final scheme = Theme.of(
            tester.element(find.byType(SizedBox).first),
          ).colorScheme;
          final expectedColor = scheme.outlineVariant.withValues(alpha: 0.3);
          final coloredBoxes = tester
              .widgetList<ColoredBox>(find.byType(ColoredBox))
              .where((c) => c.color == expectedColor);
          expect(
            coloredBoxes,
            isNotEmpty,
            reason: 'hairline 应使用 outlineVariant @ 0.3 alpha 弱化色',
          );

          // 验证 hairline **不**再用极光色（auroraGradient 已退场）。
          expect(
            find.byWidgetPredicate(
              (w) =>
                  w is DecoratedBox &&
                  w.decoration is BoxDecoration &&
                  (w.decoration as BoxDecoration).gradient is LinearGradient &&
                  ((w.decoration as BoxDecoration).gradient as LinearGradient)
                      .colors
                      .contains(const Color(0xFF5B5BD6)),
            ),
            findsNothing,
            reason: 'plan 1c：hairline 已退化为 outlineVariant，不再用极光色',
          );
        });
      },
    );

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

  group('NebulaScaffold AppBar hairline 滚动渐入（plan 1c）', () {
    testWidgets('顶部（offset=0）时 hairline 完全透明（沉浸式，无视觉冲突）', (
      tester,
    ) async {
      _withPlatform(TargetPlatform.android, () async {
        await tester.pumpWidget(
          _wrap(
            NebulaScaffold(
              appBar: AppBar(title: const Text('标题')),
              // 空 ListView + AlwaysScrollableScrollPhysics，offset 恒为 0
              body: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: List.generate(
                  20,
                  (i) => SizedBox(
                    height: 80,
                    child: Center(child: Text('item $i')),
                  ),
                ),
              ),
            ),
            themeMode: ThemeMode.dark,
          ),
        );

        // 找到 hairline 外的 Opacity（ValueListenableBuilder 构建的渐入层）
        // 至少存在 1 个 Opacity（hairline 渐入层），且初始 opacity = 0
        final hairlineOpacity = _findOpacityByValue(tester, 0.0);
        expect(
          hairlineOpacity,
          isNotNull,
          reason: '顶部（offset=0）hairline opacity 应为 0（沉浸式不显示）',
        );
      });
    });

    testWidgets('body 纵向滚动后 hairline opacity 渐入到 1', (tester) async {
      _withPlatform(TargetPlatform.android, () async {
        await tester.pumpWidget(
          _wrap(
            NebulaScaffold(
              appBar: AppBar(title: const Text('标题')),
              body: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: List.generate(
                  30,
                  (i) => SizedBox(
                    height: 80,
                    child: Center(child: Text('item $i')),
                  ),
                ),
              ),
            ),
            themeMode: ThemeMode.dark,
          ),
        );

        // 验证初始 hairline opacity = 0
        expect(_findOpacityByValue(tester, 0.0), isNotNull);

        // 模拟用户向下拖动 200dp（远超 8dp 阈值）
        await tester.drag(find.byType(ListView), const Offset(0, -200));
        await tester.pumpAndSettle();

        // 滚动后 hairline opacity = 1（8dp 阈值内完成渐入）
        final hairlineOpacity = _findOpacityByValue(tester, 1.0);
        expect(
          hairlineOpacity,
          isNotNull,
          reason: '纵向滚动 > 8dp 后 hairline opacity 应为 1（完全显示）',
        );
      });
    });

    testWidgets('body 横向滚动不应触发 hairline 渐入（避免 tag 栏误触发）', (
      tester,
    ) async {
      _withPlatform(TargetPlatform.android, () async {
        await tester.pumpWidget(
          _wrap(
            NebulaScaffold(
              appBar: AppBar(title: const Text('标题')),
              body: ListView.builder(
                scrollDirection: Axis.horizontal,
                physics: const AlwaysScrollableScrollPhysics(),
                itemCount: 30,
                itemBuilder: (_, i) => SizedBox(
                  width: 80,
                  child: Center(child: Text('item $i')),
                ),
              ),
            ),
            themeMode: ThemeMode.dark,
          ),
        );

        // 横向拖动 200dp
        await tester.drag(find.byType(ListView), const Offset(-200, 0));
        await tester.pumpAndSettle();

        // hairline opacity 仍应为 0（横向滚动被过滤）
        final hairlineOpacity = _findOpacityByValue(tester, 0.0);
        expect(
          hairlineOpacity,
          isNotNull,
          reason: '横向滚动不应触发 hairline 渐入',
        );
      });
    });

    testWidgets('hairline 渐入层应 IgnorePointer（不拦截 hitTest）', (tester) async {
      _withPlatform(TargetPlatform.android, () async {
        await tester.pumpWidget(
          _wrap(
            NebulaScaffold(
              appBar: AppBar(title: const Text('标题')),
              body: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: List.generate(
                  30,
                  (i) => SizedBox(
                    height: 80,
                    child: Center(child: Text('item $i')),
                  ),
                ),
              ),
            ),
            themeMode: ThemeMode.dark,
          ),
        );

        // 滚动后 hairline opacity > 0 时，IgnorePointer 应启用（ignoring=true）
        await tester.drag(find.byType(ListView), const Offset(0, -100));
        await tester.pumpAndSettle();

        final ignorePointers = tester.widgetList<IgnorePointer>(
          find.byType(IgnorePointer),
        );
        expect(ignorePointers, isNotEmpty);
        // 至少一个 IgnorePointer 处于 ignoring=true（hairline 完全显示时不拦截）
        expect(
          ignorePointers.any((ip) => ip.ignoring),
          isTrue,
          reason: 'hairline 完全显示时应 IgnorePointer，避免拦截 AppBar 内 hitTest',
        );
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
