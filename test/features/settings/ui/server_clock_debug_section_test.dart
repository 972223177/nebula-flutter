import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/server_clock.dart';
import 'package:nebula_flutter/core/theme/app_theme.dart';
import 'package:nebula_flutter/features/settings/ui/server_clock_debug_section.dart';

/// ServerClockDebugSection 在 debug 模式下展示 serverClock 调试信息。
///
/// 注:Widget 测试默认是 debug 模式(在 flutter test 下 `kDebugMode == true`),
/// 验证 §F 任务要求"release 不渲染 / debug 渲染"中的 debug 路径。
void main() {
  setUp(() {
    serverClock.reset();
  });

  tearDown(() {
    serverClock.reset();
  });

  Future<void> pumpSection(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: const Scaffold(
          body: SingleChildScrollView(
            child: ServerClockDebugSection(),
          ),
        ),
      ),
    );
  }

  testWidgets('debug 模式下显示"ServerClock 调试"标题', (tester) async {
    await pumpSection(tester);
    expect(find.text('ServerClock 调试'), findsOneWidget);
  });

  testWidgets('未同步时"已同步"显示"否"', (tester) async {
    await pumpSection(tester);
    expect(find.text('否'), findsOneWidget);
    // 未同步时 "服务端锚点"、"最小 RTT"、"平均 RTT" 均显示 (无)
    expect(find.text('(无)'), findsNWidgets(3));
  });

  testWidgets('recordServerNow 后"已同步"显示"是"', (tester) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    serverClock.recordServerNow(now + 1000, sentAtClientMs: now, receivedAtClientMs: now);
    await pumpSection(tester);
    expect(find.text('是'), findsOneWidget);
    // offset 应在调试行中显示(可能含负号)
    expect(find.textContaining('ms'), findsWidgets);
  });

  testWidgets('显示累计同步次数与样本数', (tester) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    serverClock.recordServerNow(now + 500, sentAtClientMs: now, receivedAtClientMs: now);
    serverClock.recordServerNow(now + 600, sentAtClientMs: now, receivedAtClientMs: now);
    await pumpSection(tester);
    expect(find.textContaining('样本数'), findsOneWidget);
    expect(find.textContaining('累计同步'), findsOneWidget);
  });

  testWidgets('不抛异常 + 不需要 Provider 注入', (tester) async {
    // 关键:ServerClock 是全局单例,不依赖 Riverpod
    // 该测试确保在最小 MaterialApp 下可正常工作
    await pumpSection(tester);
    expect(tester.takeException(), isNull);
  });
}
