import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_slidable/flutter_slidable.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';

import 'package:nebula_flutter/features/conversation/data/models/conversation_model.dart';
import 'package:nebula_flutter/features/conversation/ui/conversation_tile.dart';
import 'package:nebula_flutter/core/widgets/nebula_list_tile.dart';

ConversationModel _conv({String name = '测试会话'}) =>
    ConversationModel(conversationId: 'c1', userId: 1, name: name);

void main() {
  // 暗色极光主场必须包 NebulaBackground，否则 Scaffold 底色是 light surface，
  // 弹窗/底色断言不准。
  Widget wrap(Widget child) {
    return ProviderScope(
      child: MaterialApp(home: Scaffold(body: child)),
    );
  }

  testWidgets('onDelete 为 null 应 不含 Slidable（无侧滑）', (tester) async {
    await tester.pumpWidget(
      wrap(
        ListView(
          children: [ConversationTile(conversation: _conv(), onTap: () {})],
        ),
      ),
    );

    expect(find.byType(Slidable), findsNothing);
    expect(find.byType(NebulaListTile), findsOneWidget);
  });

  testWidgets('onDelete 不为 null 应 含 Slidable（左滑露出删除按钮）', (tester) async {
    await tester.pumpWidget(
      wrap(
        ListView(
          children: [
            ConversationTile(
              conversation: _conv(),
              onTap: () {},
              onDelete: () {},
            ),
          ],
        ),
      ),
    );

    expect(find.byType(Slidable), findsOneWidget);
    // SlidableAction 默认懒渲染（仅展开后构建），验证 endActionPane 配置。
    final slidable = tester.widget<Slidable>(find.byType(Slidable));
    expect(slidable.endActionPane, isNotNull);
    expect(slidable.endActionPane!.children, hasLength(1));
  });

  testWidgets('暗色极光主场 应 使用 NebulaListTile 替代 Card 包壳', (tester) async {
    await tester.pumpWidget(
      wrap(
        ListView(
          children: [ConversationTile(conversation: _conv(), onTap: () {})],
        ),
      ),
    );

    // 不应包含 Card widget（plan PR1B 核心改造点）。
    expect(find.byType(Card), findsNothing);
    // 应使用 NebulaListTile。
    expect(find.byType(NebulaListTile), findsOneWidget);
  });

  testWidgets(
    'Slidable 的 endActionPane 应 含 BehindMotion + delete SlidableAction',
    (tester) async {
      await tester.pumpWidget(
        wrap(
          ListView(
            children: [
              ConversationTile(
                conversation: _conv(),
                onTap: () {},
                onDelete: () {},
              ),
            ],
          ),
        ),
      );

      final slidable = tester.widget<Slidable>(find.byType(Slidable));
      expect(slidable.endActionPane, isNotNull);
      expect(
        slidable.endActionPane!.motion,
        isA<BehindMotion>(),
        reason: '左滑应露出动作面板（iOS Mail 风格），不应使用 drawer/收缩式',
      );
      // children 是 [SlidableAction(delete)] 配置，配置对象始终可读
      // （不依赖 widget tree 渲染）。SlidableAction.icon/label 通过 configuration 访问：
      final action = slidable.endActionPane!.children.first as SlidableAction;
      expect(action.icon, Icons.delete_outline);
      expect(action.label, '删除');
      expect(action.backgroundColor, isNotNull);
      expect(action.foregroundColor, isNotNull);
    },
  );

  testWidgets('点击 SlidableAction 应 触发 NebulaDialog 二次确认', (tester) async {
    await tester.pumpWidget(
      wrap(
        ListView(
          children: [
            ConversationTile(
              conversation: _conv(),
              onTap: () {},
              onDelete: () {},
            ),
          ],
        ),
      ),
    );

    final slidable = tester.widget<Slidable>(find.byType(Slidable));
    final action = slidable.endActionPane!.children.first as SlidableAction;
    action.onPressed!.call(_FakeContext(tester.element(find.byType(Slidable))));

    await tester.pumpAndSettle();

    // 二次确认 Dialog 弹出
    expect(find.text('删除会话'), findsOneWidget);
    expect(find.textContaining('确定删除与'), findsOneWidget);
    expect(find.text('删除'), findsWidgets); // 标题 + 按钮都有"删除"
  });

  testWidgets('长按 应 程序化展开 Slidable（动作面板渲染）', (tester) async {
    await tester.pumpWidget(
      wrap(
        ListView(
          children: [
            ConversationTile(
              conversation: _conv(),
              onTap: () {},
              onDelete: () {},
            ),
          ],
        ),
      ),
    );

    // 初始状态：未展开（ratio == 0）。需用 Slidable 子树内 context 取 controller。
    final el = tester.element(find.byType(NebulaListTile));
    final controller = Slidable.of(el)!;
    expect(controller.ratio, 0);

    // 复现 [_onLongPress] 的核心行为：经 Slidable.of 拿到 Slidable 内部自管的
    // controller 并程序化展开。
    // 注意：不直接用 tester.longPress 触发真实手势——真实手势会与
    // SlidableGestureDetector 的水平拖拽识别竞争，导致 animateTo 动画与手势
    // dispatch 反复争用 ticker，pumpAndSettle 永不结束而卡死（属真机/人工验证
    // 边界，DEFERRED）。此处直接驱动 controller 验证「Slidable.of 能取到内部
    // controller 且可展开」这一修复核心契约。
    // 用显式 pump(250ms) 覆盖 200ms 默认动画时长，避免 pumpAndSettle 卡死。
    // 不 await openEndActionPane() 的返回 Future：该 Future 依赖动画 ticker
    // 完成，测试协程里 await 它会阻塞 pump 调度死锁（ticker 需 pump 推进、
    // 而 pump 在 await 之后无法执行）。fire-and-forget 启动后用 pumpAndSettle 推进。
    // ignore: unawaited_futures
    controller.openEndActionPane();
    await tester.pumpAndSettle();

    // 展开后 controller.ratio 绝对值 > 0（end pane 展开时 direction=-1 → 负值）。
    expect(controller.ratio.abs(), greaterThan(0),
        reason: 'Slidable.of().openEndActionPane() 应展开右端动作面板（露出删除）');
  });

  testWidgets('widget 树重建 应 复位展开态（无孤儿展开残留）', (tester) async {
    // 复现用户报告：启动 loading→loaded 的 AnimatedSwitcher 切换、或后台
    // 回前台整树重建时，曾因 tile 持久持有 SlidableController 跨重建存活，
    // 导致某 tile 残留展开且无法收起。修复后 controller 由 Slidable 内部
    // 自管，重建即复位 closed。
    Widget buildTile(Key key) => wrap(
          ListView(
            key: key,
            children: [
              ConversationTile(
                conversation: _conv(),
                onTap: () {},
                onDelete: () {},
              ),
            ],
          ),
        );

    await tester.pumpWidget(buildTile(const Key('v1')));
    final v1El = tester.element(find.byType(NebulaListTile));
    final v1Controller = Slidable.of(v1El)!;
    // 不 await：同上，避免 ticker/pump 死锁。
    // ignore: unawaited_futures
    v1Controller.openEndActionPane();
    await tester.pumpAndSettle();
    expect(v1Controller.ratio.abs(), greaterThan(0), reason: '展开应成功');

    // 模拟整树重建（不同 key 触发 ListView 子 subtree 重建）。
    await tester.pumpWidget(buildTile(const Key('v2')));
    await tester.pump(const Duration(milliseconds: 250));
    final v2El = tester.element(find.byType(NebulaListTile));
    final v2Controller = Slidable.of(v2El)!;

    expect(v2Controller.ratio, 0,
        reason: '重建后展开态应复位，不应残留已展开的侧滑菜单');
  });

  testWidgets('onDelete 为 null 时 长按 应 不展开 Slidable', (tester) async {
    await tester.pumpWidget(
      wrap(
        ListView(
          children: [ConversationTile(conversation: _conv(), onTap: () {})],
        ),
      ),
    );

    // onDelete 为 null 时没有 Slidable，长按也不应触发任何展开。
    expect(find.byType(Slidable), findsNothing);
    // 长按不应报错（无 Slidable 则 Slidable.of 返回 null，_onLongPress 直接 return）
    await tester.longPress(find.byType(ConversationTile));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byType(Slidable), findsNothing);
  });

  // 时间格式化纯函数边界测试（固定时钟注入，避免依赖真实 now）。
  // 选取一个已知周日作为基准：2026-07-19 12:00（Sunday）。
  final fixedNow = DateTime(2026, 7, 19, 12, 0);

  group('formatConversationTime 边界', () {
    test('ts 为 null 应 返回空串', () {
      expect(formatConversationTime(null, fixedNow), '');
    });

    test('ts 为 0 应 返回空串', () {
      expect(formatConversationTime(0, fixedNow), '');
    });

    test('今天 应 返回 HH:mm', () {
      // 与基准同日的另一个时刻（09:30）
      final dt = DateTime(2026, 7, 19, 9, 30);
      expect(formatConversationTime(dt.millisecondsSinceEpoch, fixedNow),
          '09:30');
    });

    test('昨天 应 返回 昨天', () {
      final dt = fixedNow.subtract(const Duration(days: 1, hours: 3));
      expect(formatConversationTime(dt.millisecondsSinceEpoch, fixedNow),
          '昨天');
    });

    test('7 天内（不含今/昨）应 返回星期几', () {
      // 3 天前（周四）→ EEEE 星期四
      final dt = fixedNow.subtract(const Duration(days: 3));
      expect(formatConversationTime(dt.millisecondsSinceEpoch, fixedNow),
          DateFormat('EEEE').format(dt));
    });

    test('恰好 7 天前 应 回落 MM/dd', () {
      // 7 天前：date-only 早于 (now-7天) 的同一时刻，isAfter 为 false
      final dt = fixedNow.subtract(const Duration(days: 7));
      expect(formatConversationTime(dt.millisecondsSinceEpoch, fixedNow),
          matches(RegExp(r'^\d{2}/\d{2}$')));
    });

    test('超过 7 天 应 返回 MM/dd', () {
      final dt = fixedNow.subtract(const Duration(days: 10));
      expect(formatConversationTime(dt.millisecondsSinceEpoch, fixedNow),
          matches(RegExp(r'^\d{2}/\d{2}$')));
    });
  });
}

/// 用于 SlidableAction.onPressed 的 BuildContext 模拟。
class _FakeContext implements BuildContext {
  final BuildContext _inner;
  _FakeContext(this._inner);

  @override
  dynamic noSuchMethod(Invocation invocation) {
    return _inner;
  }
}
