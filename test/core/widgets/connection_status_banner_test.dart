// Phase 27 — ConnectionStatusBanner 回归测试。
//
// 关键回归点：原 `ref.listen` 回调里改 `_state` 不会触发 build() rebuild，
// 加上 `setState` 包装后才正确反映事件。本测试验证事件驱动的 rebuild 链路。
//
// 覆盖：
// - 初始 idle 状态无文案
// - connecting 事件 → banner 显示「连接中…」
// - disconnected 事件 → 显示「网络断开」+ 「重试」按钮
// - connected 事件 → 显示「已连接」；2s 后 autoHide 回 idle（无文案）
// - 多次状态切换 → 每次都 rebuild（防止 ref.listen 断链）
// - dispose 后再触发事件不抛异常

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/grpc/connection_provider.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_isolate_event.dart';
import 'package:nebula_flutter/core/widgets/connection_status_banner.dart';

/// 用 Scaffold + Stack 包裹 banner：banner 的根是 Positioned，需在 Stack 内。
/// app_shell.dart 也按此契约放在 Stack[children]。
Widget _wrap({required Widget child}) {
  return MaterialApp(
    home: Scaffold(
      appBar: AppBar(),
      body: SizedBox(
        height: 600,
        child: Stack(fit: StackFit.expand, children: [child]),
      ),
    ),
  );
}

void main() {
  group('ConnectionStatusBanner 事件驱动的 rebuild', () {
    late StreamController<ConnectionStateEvent> events;

    setUp(() {
      events = StreamController<ConnectionStateEvent>.broadcast();
    });

    tearDown(() async {
      await events.close();
    });

    Future<void> pumpBanner(WidgetTester tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            connectionEventProvider.overrideWith((ref) => events.stream),
          ],
          child: _wrap(child: const ConnectionStatusBanner()),
        ),
      );
      // 初始 build（含 idle 渲染）
      await tester.pump();
    }

    testWidgets('初始 idle 状态无文案', (tester) async {
      await pumpBanner(tester);

      // 初始 idle 状态下：build 出 Positioned 但 SlideTransition offset=-1.2，
      // 视觉全屏外。但 _buildMessage 返回 '' —— 通过 find.text('连接中…') 验证
      // 一定不存在。
      expect(find.text('连接中…'), findsNothing);
      expect(find.text('已连接'), findsNothing);
      expect(find.text('网络断开'), findsNothing);
    });

    testWidgets('connecting 事件 → banner 显示「连接中…」', (tester) async {
      await pumpBanner(tester);

      events.add(const ConnectionStateEvent(type: ConnectionStateType.connecting));
      await tester.pump(); // 处理 microtask
      await tester.pump(const Duration(milliseconds: 500)); // 过弹性滑入动画

      expect(find.text('连接中…'), findsOneWidget);
    });

    testWidgets('disconnected 事件 → 显示「网络断开」+「重试」按钮',
        (tester) async {
      await pumpBanner(tester);

      events.add(const ConnectionStateEvent(type: ConnectionStateType.disconnected));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('网络断开'), findsOneWidget);
      expect(find.text('重试'), findsOneWidget);
    });

    testWidgets('connected 2s 后 autoHide 回 idle（无文案）', (tester) async {
      await pumpBanner(tester);

      events.add(const ConnectionStateEvent(type: ConnectionStateType.connected));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('已连接'), findsOneWidget);

      // 触发 2s autoHide Timer
      await tester.pump(const Duration(seconds: 2, milliseconds: 500));

      expect(find.text('已连接'), findsNothing);
    });

    testWidgets('connecting → connected 连环事件 → 每次都 rebuild',
        (tester) async {
      await pumpBanner(tester);

      events.add(const ConnectionStateEvent(type: ConnectionStateType.connecting));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('连接中…'), findsOneWidget);

      events.add(const ConnectionStateEvent(type: ConnectionStateType.connected));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('已连接'), findsOneWidget);
      expect(find.text('连接中…'), findsNothing);
    });

    testWidgets('disposed 后再触发事件不抛异常', (tester) async {
      await pumpBanner(tester);

      // 卸载 widget
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();

      // 后到达的事件不应抛 setState-after-dispose
      expect(
        () => events.add(const ConnectionStateEvent(
          type: ConnectionStateType.connected,
        )),
        returnsNormally,
      );
      await tester.pump();
    });
  });
}
