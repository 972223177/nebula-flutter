import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/widgets/nebula_dialog.dart';
import 'package:nebula_flutter/core/widgets/nebula_sheet.dart';

/// NebulaDialog / NebulaSheet 的 dismiss 行为测试。
///
/// 验证 2026-07 改造后所有 helper 入口默认允许点击遮罩/系统返回键关闭,
/// 且可在调用方按需禁用:
/// - Dialog:`barrierDismissible`(默认 true)
/// - Sheet:`isDismissible`(默认 true)
/// - Async 弹窗:loading 态**也**允许关闭(业务自行取消/回滚)
void main() {
  group('NebulaDialog', () {
    testWidgets('confirm → 点击遮罩应关闭', (tester) async {
      Future<bool?>? result;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(builder: (ctx) {
            return ElevatedButton(
              onPressed: () {
                result = NebulaDialog.confirm(
                  ctx,
                  title: '测试',
                  message: '消息',
                );
              },
              child: const Text('open'),
            );
          }),
        ),
      ));

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('测试'), findsOneWidget);

      // 模拟系统返回键(等价于 barrier dismiss)
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(find.text('测试'), findsNothing, reason: 'confirm 默认应允许 dismiss');
      expect(await result, isFalse, reason: 'barrier dismiss 视作用户取消');
    });

    testWidgets('destructive → 默认 barrierDismissible=true', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(builder: (ctx) {
            return ElevatedButton(
              onPressed: () => NebulaDialog.destructive(
                ctx,
                title: '退出',
                message: '确定退出?',
              ),
              child: const Text('open'),
            );
          }),
        ),
      ));

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('退出'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('退出'), findsNothing, reason: 'destructive 默认允许 dismiss');
    });

    testWidgets('input → 点击遮罩应关闭', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(builder: (ctx) {
            return ElevatedButton(
              onPressed: () => NebulaDialog.input(
                ctx,
                title: '编辑',
                hint: '请输入',
              ),
              child: const Text('open'),
            );
          }),
        ),
      ));

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('编辑'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('编辑'), findsNothing);
    });

    testWidgets(
        'confirmAsync → init 态点击遮罩应关闭(行为变更:不再有 PopScope 拦截)',
        (tester) async {
      final hang = Completer<bool>();
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(builder: (ctx) {
            return ElevatedButton(
              onPressed: () => NebulaDialog.confirmAsync(
                ctx,
                title: '提交',
                message: '确定?',
                onConfirm: () => hang.future,
              ),
              child: const Text('open'),
            );
          }),
        ),
      ));

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('提交'), findsOneWidget);

      // 模拟系统返回键 → 即使 onConfirm 还在跑,dialog 也应允许关闭
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('提交'), findsNothing,
          reason: 'init 态点击遮罩/返回键应关闭(2026-07 行为变更)');
      // 释放 Completer 避免泄漏
      hang.complete(false);
    });

    testWidgets(
        'confirmAsync → loading 态也允许 dismiss(2026-07 行为变更)',
        (tester) async {
      final hang = Completer<bool>();
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(builder: (ctx) {
            return ElevatedButton(
              onPressed: () => NebulaDialog.confirmAsync(
                ctx,
                title: '提交',
                message: '确定?',
                onConfirm: () => hang.future,
              ),
              child: const Text('open'),
            );
          }),
        ),
      ));

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      // 点击"确定"按钮进入 loading 态
      await tester.tap(find.text('确定'));
      // loading 态有 CircularProgressIndicator 无限动画,
      // 不能用 pumpAndSettle,改用 pump 推进一帧
      await tester.pump();
      expect(find.text('正在处理...'), findsOneWidget,
          reason: '已进入 loading 态');

      // loading 态下按系统返回键 → 也应允许关闭
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('正在处理...'), findsNothing,
          reason: 'loading 态默认也允许 dismiss,业务自行取消');
      hang.complete(false);
    });

    testWidgets(
        'confirmAsync → 显式 barrierDismissible=false 时 loading 态不关闭',
        (tester) async {
      final hang = Completer<bool>();
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(builder: (ctx) {
            return ElevatedButton(
              onPressed: () => NebulaDialog.confirmAsync(
                ctx,
                title: '提交',
                message: '确定?',
                barrierDismissible: false,
                onConfirm: () => hang.future,
              ),
              child: const Text('open'),
            );
          }),
        ),
      ));

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('确定'));
      await tester.pump();
      expect(find.text('正在处理...'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.text('正在处理...'), findsOneWidget,
          reason: '显式 barrierDismissible=false 时 loading 态保持');
      hang.complete(false);
    });
  });

  group('NebulaSheet', () {
    testWidgets('menu → 点击遮罩应关闭', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(builder: (ctx) {
            return ElevatedButton(
              onPressed: () => NebulaSheet.menu(
                ctx,
                items: [
                  NebulaMenuItem(
                    icon: Icons.star,
                    title: '选项1',
                    onTap: () {},
                  ),
                ],
              ),
              child: const Text('open'),
            );
          }),
        ),
      ));

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('选项1'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('选项1'), findsNothing, reason: 'menu 默认允许 dismiss');
    });

    testWidgets('singleSelect → 点击遮罩应关闭', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(builder: (ctx) {
            return ElevatedButton(
              onPressed: () => NebulaSheet.singleSelect<String>(
                ctx,
                title: '选择',
                values: const [('A', 'a'), ('B', 'b')],
              ),
              child: const Text('open'),
            );
          }),
        ),
      ));

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('选择'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('选择'), findsNothing);
    });

    testWidgets(
        'singleSelectAsync → loading 态也允许 dismiss(2026-07 行为变更)',
        (tester) async {
      final hang = Completer<void>();
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(builder: (ctx) {
            return ElevatedButton(
              onPressed: () => NebulaSheet.singleSelectAsync<String>(
                ctx,
                initial: 'a',
                values: const [('A', 'a'), ('B', 'b')],
                onSelect: (_) => hang.future,
              ),
              child: const Text('open'),
            );
          }),
        ),
      ));

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      // 选 B 触发 onSelect → 进入 loading 态
      await tester.tap(find.text('B'));
      // loading 态有 CircularProgressIndicator 无限动画,改用 pump
      await tester.pump();
      expect(find.text('正在保存...'), findsOneWidget,
          reason: '已进入 loading 态');

      // loading 态下按系统返回键 → 也应允许关闭
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('正在保存...'), findsNothing,
          reason: 'loading 态默认也允许 dismiss');
      hang.complete();
    });

    testWidgets(
        'singleSelectAsync → 显式 isDismissible=false 时 loading 态不关闭',
        (tester) async {
      final hang = Completer<void>();
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(builder: (ctx) {
            return ElevatedButton(
              onPressed: () => NebulaSheet.singleSelectAsync<String>(
                ctx,
                initial: 'a',
                values: const [('A', 'a'), ('B', 'b')],
                onSelect: (_) => hang.future,
                isDismissible: false,
                enableDrag: false,
              ),
              child: const Text('open'),
            );
          }),
        ),
      ));

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('B'));
      await tester.pump();
      expect(find.text('正在保存...'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.text('正在保存...'), findsOneWidget,
          reason: '显式 isDismissible=false 时 loading 态保持');
      hang.complete();
    });
  });
}
