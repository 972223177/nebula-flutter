import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/platform_capability/platform_capability_detector.dart';
import 'package:nebula_flutter/features/ai/data/oom_monitor.dart';
import 'package:nebula_flutter/features/ai/providers/oom_monitor_provider.dart';
import 'package:nebula_flutter/features/ai/ui/oom_banner.dart';

class FakeOomDetector extends PlatformCapabilityDetector {
  FakeOomDetector(this.availableBytes);
  int availableBytes;
  @override
  Future<int> getAvailableMemoryBytes() async => availableBytes;
}

Widget _wrap(OomMonitor monitor) => ProviderScope(
      overrides: [oomMonitorProvider.overrideWithValue(monitor)],
      child: MaterialApp(
        home: Scaffold(body: OomBanner(onRecover: () {}, onDismiss: () {})),
      ),
    );

void main() {
  testWidgets('Safe 态返回 SizedBox.shrink（无警告文案）', (tester) async {
    final monitor = OomMonitor(FakeOomDetector(500 * 1024 * 1024));
    await tester.pumpWidget(_wrap(monitor));
    expect(find.text('内存紧张'), findsNothing);
    expect(find.text('内存严重不足'), findsNothing);
    monitor.dispose();
  });

  testWidgets('Critical 态含「释放内存」FilledButton + errorContainer 文案',
      (tester) async {
    final monitor = OomMonitor(FakeOomDetector(50 * 1024 * 1024));
    monitor.status.value = const OomStatusCritical();
    await tester.pumpWidget(_wrap(monitor));
    await tester.pump();
    expect(find.text('内存严重不足：AI 回复已暂停，请释放内存后继续'),
        findsOneWidget);
    expect(find.text('释放内存'), findsOneWidget);
    monitor.dispose();
  });

  testWidgets('Warning 态无恢复按钮', (tester) async {
    final monitor = OomMonitor(FakeOomDetector(100 * 1024 * 1024));
    monitor.status.value = const OomStatusWarning();
    await tester.pumpWidget(_wrap(monitor));
    await tester.pump();
    expect(find.text('内存紧张：AI 推理可能变慢，建议关闭其他应用'),
        findsOneWidget);
    expect(find.text('释放内存'), findsNothing);
    monitor.dispose();
  });
}
