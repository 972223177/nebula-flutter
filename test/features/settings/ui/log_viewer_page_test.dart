import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/theme/app_theme.dart';
import 'package:nebula_flutter/core/utils/nebula_logger.dart';
import 'package:nebula_flutter/features/settings/ui/log_viewer_page.dart';

/// LogViewerPage Widget 测试。
///
/// 验证:
/// - 空状态渲染
/// - 日志列表渲染 + 级别着色
/// - Tag 过滤（FilterChip 展示与选中）
/// - 复制按钮存在
void main() {
  setUp(() {
    LogBuffer.clear();
  });

  tearDown(() {
    LogBuffer.clear();
  });

  // ignore: no_leading_underscores_for_local_identifiers
  Widget _buildPage() =>
      MaterialApp(theme: AppTheme.light, home: const LogViewerPage());

  // ── 空状态 ──

  testWidgets('无日志时应显示"暂无日志"', (tester) async {
    await tester.pumpWidget(_buildPage());
    expect(find.text('暂无日志'), findsOneWidget);
  });

  // ── 日志列表渲染 ──

  testWidgets('有日志时应在列表中展示消息和 tag', (tester) async {
    LogBuffer.add(
      LogEntry(
        timestamp: DateTime(2026, 7, 4, 22, 0, 0),
        level: LogLevel.info,
        tag: 'GrpcEngine',
        message: 'gRPC 已连接',
      ),
    );
    LogBuffer.add(
      LogEntry(
        timestamp: DateTime(2026, 7, 4, 22, 0, 1),
        level: LogLevel.warning,
        tag: 'ChatRepo',
        message: '消息发送重试',
      ),
    );

    await tester.pumpWidget(_buildPage());

    // 消息内容存在
    expect(find.text('gRPC 已连接'), findsOneWidget);
    expect(find.text('消息发送重试'), findsOneWidget);

    // tag 标签存在（未选中 filter 时展示 inline tag）
    expect(find.text('GrpcEngine'), findsOneWidget);
    expect(find.text('ChatRepo'), findsOneWidget);

    // 级别标签存在
    expect(find.text('INFO'), findsOneWidget);
    expect(find.text('WARN'), findsOneWidget);
  });

  // ── Tag 过滤 ──

  testWidgets('FilterChip 展示去重 tag 列表并可筛选', (tester) async {
    LogBuffer.add(
      LogEntry(
        timestamp: DateTime(2026, 7, 4, 22, 0, 0),
        level: LogLevel.info,
        tag: 'GrpcEngine',
        message: '连接成功',
      ),
    );
    LogBuffer.add(
      LogEntry(
        timestamp: DateTime(2026, 7, 4, 22, 0, 1),
        level: LogLevel.error,
        tag: 'AuthRepo',
        message: '认证失败',
      ),
    );
    LogBuffer.add(
      LogEntry(
        timestamp: DateTime(2026, 7, 4, 22, 0, 2),
        level: LogLevel.info,
        tag: 'GrpcEngine',
        message: '心跳正常',
      ),
    );

    await tester.pumpWidget(_buildPage());

    // "全部" chip + 两个 tag chip
    expect(find.byType(FilterChip), findsNWidgets(3));
    expect(find.textContaining('全部'), findsOneWidget);

    // 选中 AuthRepo tag（FilterChip 文本含计数）
    await tester.tap(find.widgetWithText(FilterChip, 'AuthRepo (1)'));
    await tester.pump();

    // 只显示 AuthRepo 的日志
    expect(find.text('认证失败'), findsOneWidget);
    expect(find.text('连接成功'), findsNothing);
    expect(find.text('心跳正常'), findsNothing);
  });

  testWidgets('选中 tag 再点击可取消过滤恢复全部', (tester) async {
    LogBuffer.add(
      LogEntry(
        timestamp: DateTime(2026, 7, 4, 22, 0, 0),
        level: LogLevel.info,
        tag: 'GrpcEngine',
        message: '连接成功',
      ),
    );
    LogBuffer.add(
      LogEntry(
        timestamp: DateTime(2026, 7, 4, 22, 0, 1),
        level: LogLevel.error,
        tag: 'AuthRepo',
        message: '认证失败',
      ),
    );

    await tester.pumpWidget(_buildPage());

    // 选中 GrpcEngine（FilterChip 文本含计数）
    final grpcChip = find.widgetWithText(FilterChip, 'GrpcEngine (1)');
    await tester.tap(grpcChip);
    await tester.pump();
    expect(find.text('认证失败'), findsNothing);

    // 再次点击取消选中
    await tester.tap(grpcChip);
    await tester.pump();
    expect(find.text('认证失败'), findsOneWidget);
  });

  // ── 复制按钮 ──

  testWidgets('AppBar 复制按钮存在', (tester) async {
    await tester.pumpWidget(_buildPage());
    expect(find.byIcon(Icons.copy), findsOneWidget);
  });

  // ── 2.3 回归：定时器隔离到列表子组件，新增日志仍能在 1s 内出现 ──

  testWidgets('运行中添加日志经 1s 定时器应出现在列表（不影响日志输出）',
      (tester) async {
    await tester.pumpWidget(_buildPage());
    expect(find.text('运行时新增日志'), findsNothing);

    LogBuffer.add(
      LogEntry(
        timestamp: DateTime(2026, 7, 4, 22, 0, 0),
        level: LogLevel.info,
        tag: 'Timer',
        message: '运行时新增日志',
      ),
    );

    // 等待一次 1s tick（不用 pumpAndSettle，避免周期定时器挂起）。
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('运行时新增日志'), findsOneWidget);
  });

  // ── 展开态按条目 id 记录（修复索引漂移，见 2.6 同类问题）──

  testWidgets('超长日志可展开收起，且各条目按 id 独立记录不因新增日志漂移',
      (tester) async {
    const longMsg = 'l0\nl1\nl2\nl3\nl4\nl5\nl6\nl7\nl8\nl9\nl10'; // ≥10 换行 → 可溢出展开
    LogBuffer.add(LogEntry(
      timestamp: DateTime(2026, 7, 4, 22, 0, 0),
      level: LogLevel.info,
      tag: 'A',
      message: longMsg,
    ));
    LogBuffer.add(LogEntry(
      timestamp: DateTime(2026, 7, 4, 22, 0, 1),
      level: LogLevel.info,
      tag: 'B',
      message: longMsg,
    ));

    await tester.pumpWidget(_buildPage());

    // 初始两条均可展开，无收起图标
    expect(find.byIcon(Icons.expand_more), findsNWidgets(2));
    expect(find.byIcon(Icons.expand_less), findsNothing);

    // 点击第一条的 expand_more 图标展开
    await tester.tap(find.byIcon(Icons.expand_more).first, warnIfMissed: true);
    await tester.pump(const Duration(milliseconds: 100));

    // 展开后该条出现收起图标，另一条仍展开更多
    expect(find.byIcon(Icons.expand_more), findsNWidgets(1));
    expect(find.byIcon(Icons.expand_less), findsOneWidget);

    // 新增一条日志后，已展开态不丢失（按 id 记录，而非随索引漂移）
    LogBuffer.add(LogEntry(
      timestamp: DateTime(2026, 7, 4, 22, 0, 2),
      level: LogLevel.info,
      tag: 'C',
      message: '短消息',
    ));
    await tester.pump(const Duration(seconds: 1)); // 等 1s 定时器刷新列表
    expect(find.byIcon(Icons.expand_less), findsOneWidget);

    // 收起第一条，独立不影响其他条目
    await tester.tap(find.byIcon(Icons.expand_less).first, warnIfMissed: true);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byIcon(Icons.expand_less), findsNothing);
    expect(find.byIcon(Icons.expand_more), findsNWidgets(2));
  });
}
