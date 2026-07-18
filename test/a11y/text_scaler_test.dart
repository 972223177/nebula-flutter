import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golden_toolkit/golden_toolkit.dart';

import 'package:nebula_flutter/core/theme/app_theme.dart';
import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/app_text.dart';
import 'package:nebula_flutter/core/widgets/nebula_list_tile.dart';
import 'package:nebula_flutter/core/widgets/nebula_icon.dart';

/// 自包含主题化屏幕（无 Riverpod 依赖）：AppBar + 一个由若干
/// [NebulaListTile] / Card / [AppText] 组成的滚动列表 + 一个 FAB。
///
/// 用于验证在 textScaler 放大下无文字截断 / 布局溢出（A11Y-04）。
Widget _buildThemeScreen(Brightness brightness) {
  final theme = brightness == Brightness.dark ? AppTheme.dark : AppTheme.light;
  return MaterialApp(
    theme: theme,
    home: Scaffold(
      appBar: AppBar(title: const Text('设置')),
      floatingActionButton: FloatingActionButton(
        onPressed: () {},
        child: const NebulaIcon(NebulaIconSet.add),
      ),
      body: SingleChildScrollView(
        child: Padding(
          padding: AppSpacing.page,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('外观', style: AppText(theme.colorScheme, brightness).title),
              const SizedBox(height: AppSpacing.sm),
              Card(
                child: Column(
                  children: [
                    NebulaListTile(
                      leading: const NebulaIcon(NebulaIconSet.person),
                      title: Text(
                        '主题模式',
                        style:
                            AppText(theme.colorScheme, brightness).body,
                      ),
                      subtitle: Text(
                        '暗色极光 / 浅色',
                        style: AppText(theme.colorScheme, brightness)
                            .body
                            .copyWith(color: theme.colorScheme.onSurfaceVariant),
                      ),
                      trailing: const NebulaIcon(NebulaIconSet.more),
                    ),
                    NebulaListTile(
                      leading: const NebulaIcon(NebulaIconSet.notifications),
                      title: Text(
                        '通知偏好',
                        style:
                            AppText(theme.colorScheme, brightness).body,
                      ),
                      subtitle: Text(
                        '消息与 @提及',
                        style: AppText(theme.colorScheme, brightness)
                            .body
                            .copyWith(color: theme.colorScheme.onSurfaceVariant),
                      ),
                      trailing: const NebulaIcon(NebulaIconSet.more),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              Text('隐私', style: AppText(theme.colorScheme, brightness).title),
              const SizedBox(height: AppSpacing.sm),
              Card(
                child: NebulaListTile(
                  leading: const NebulaIcon(NebulaIconSet.group),
                  title: Text(
                    '好友申请模式',
                    style: AppText(theme.colorScheme, brightness).body,
                  ),
                  subtitle: const Text(
                    '这是一段较长较长的次级说明文本，用于验证在 textScaler '
                    '放大到 2.0 时是否仍然保持不截断、不溢出父容器边界。',
                  ),
                  trailing: const NebulaIcon(NebulaIconSet.more),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// 断言页面内未发生文字截断 / 布局溢出（A11Y-04 核心检查）。
///
/// Flutter 在布局溢出时（RenderFlex overflow / 文字超出父约束）会向
/// [tester.takeException] 抛出断言异常，因此 takeException()==null 即证明
/// 无截断 / 无溢出。同时核实屏幕内可见至少若干个 Text（确保断言真正生效）。
void _expectNoTextOverflow(WidgetTester tester) {
  // 1) 无布局溢出异常（overflow 会在 pump 时抛异常）。
  expect(tester.takeException(), isNull);
  // 2) 屏幕内确实渲染了关键文本（保证断言非空、非误判）。
  expect(find.byType(Text), findsWidgets);
  // 3) 可滚动区域存在（内容在 textScaler 放大后仍由 SingleChildScrollView 容纳，
  //    不撑破固定视口）。
  expect(find.byType(SingleChildScrollView), findsWidgets);
  // 4) 长次级文本已渲染且水平方向未被裁剪（在 400 宽视口内，无横向溢出）。
  final longText = find.text(
    '这是一段较长较长的次级说明文本，用于验证在 textScaler '
    '放大到 2.0 时是否仍然保持不截断、不溢出父容器边界。',
  );
  expect(longText, findsOneWidget);
  final rect = tester.getRect(longText);
  expect(rect.left, greaterThanOrEqualTo(0));
  expect(rect.right, lessThanOrEqualTo(400));
}

void main() {
  setUpAll(() async {
    await loadAppFonts();
  });

  group('A11Y-04 textScaler 无截断 (settings / conversation 风格屏幕)', () {
    for (final scale in const [1.5, 2.0]) {
      testWidgets('dark 屏幕 textScaler=$scale 无截断/溢出', (tester) async {
        tester.view.physicalSize = const Size(400, 800);
        tester.view.devicePixelRatio = 1;
        await tester.pumpWidget(
          MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: _buildThemeScreen(Brightness.dark),
          ),
        );
        await tester.pumpAndSettle();
        _expectNoTextOverflow(tester);
      });

      testWidgets('light 屏幕 textScaler=$scale 无截断/溢出', (tester) async {
        tester.view.physicalSize = const Size(400, 800);
        tester.view.devicePixelRatio = 1;
        await tester.pumpWidget(
          MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: _buildThemeScreen(Brightness.light),
          ),
        );
        await tester.pumpAndSettle();
        _expectNoTextOverflow(tester);
      });
    }
  });
}
