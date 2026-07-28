import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/grpc/connection_event.dart';
import 'package:nebula_flutter/core/services/grpc/connection_provider.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_isolate_event.dart';
import 'package:nebula_flutter/core/theme/app_theme.dart';
import 'package:nebula_flutter/core/widgets/connection_status_banner.dart';

void main() {
  group('ConnectionStatusPill', () {
    late StreamController<ConnectionStateEvent> events;
    late StreamController<ConnectionEvent> authEvents;

    Widget buildApp(WidgetTester tester, Widget pill) {
      events = StreamController<ConnectionStateEvent>.broadcast();
      authEvents = StreamController<ConnectionEvent>.broadcast();
      final container = ProviderContainer(overrides: [
        connectionEventProvider.overrideWith((ref) => events.stream),
        connectionAuthEventProvider.overrideWith((ref) => authEvents.stream),
      ]);
      addTearDown(() {
        events.close();
        authEvents.close();
      });
      // 方块挂在 ProviderScope 内（与 app_shell 的 Stack 同构），并处于 Stack 中
      // 以匹配 Positioned 布局。
      return MaterialApp(
        theme: AppTheme.dark,
        home: Scaffold(
          appBar: AppBar(title: const Text('chat')),
          body: const SizedBox.expand(),
        ),
        builder: (_, child) => UncontrolledProviderScope(
          container: container,
          child: Stack(fit: StackFit.expand, children: [child!, pill]),
        ),
      );
    }

    testWidgets('连接断开事件显示网络断开', (tester) async {
      await tester.pumpWidget(
        ProviderScope(child: buildApp(tester, const ConnectionStatusPill())),
      );
      await tester.pumpAndSettle();
      events.add(const ConnectionStateEvent(
        type: ConnectionStateType.disconnected,
        message: '已断开连接',
      ));
      await tester.pumpAndSettle();
      expect(find.text('网络断开'), findsOneWidget);
    });

    testWidgets('连接成功事件显示已连接并在2秒后自动隐藏', (tester) async {
      await tester.pumpWidget(
        ProviderScope(child: buildApp(tester, const ConnectionStatusPill())),
      );
      await tester.pumpAndSettle();
      events.add(const ConnectionStateEvent(
        type: ConnectionStateType.connected,
        message: '已连接',
      ));
      await tester.pumpAndSettle();
      expect(find.text('已连接'), findsOneWidget);
      await tester.pumpAndSettle(const Duration(seconds: 2));
      expect(find.text('已连接'), findsNothing);
    });

    testWidgets('FailedAuth 事件显示身份验证失败并带重新登录按钮', (tester) async {
      await tester.pumpWidget(
        ProviderScope(child: buildApp(tester, const ConnectionStatusPill())),
      );
      await tester.pumpAndSettle();
      authEvents.add(const FailedAuth(code: 1101));
      await tester.pumpAndSettle();
      expect(find.text('身份验证失败，请重新登录'), findsOneWidget);
      expect(find.widgetWithText(TextButton, '重新登录'), findsOneWidget);
    });
  });
}
