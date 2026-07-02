import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/server_clock.dart';
import 'package:nebula_flutter/core/theme/app_theme.dart';
import 'package:nebula_flutter/features/settings/ui/settings_page.dart';

/// SettingsPage 渲染 smoke 测试。
///
/// 验证:
/// - 主题切换 ListTile 存在
/// - ServerClock debug section 在 debug 模式下被挂载(§F 任务)
void main() {
  setUp(() {
    serverClock.reset();
  });

  tearDown(() {
    serverClock.reset();
  });

  testWidgets('渲染主题切换 + debug section', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.light,
          home: const SettingsPage(),
        ),
      ),
    );
    expect(find.text('设置'), findsOneWidget); // AppBar
    expect(find.text('主题模式'), findsOneWidget);
    expect(find.text('ServerClock 调试'), findsOneWidget); // debug section
  });
}
