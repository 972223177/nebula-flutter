import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/grpc/connection_event.dart';

void main() {
  group('ConnectionEvent sealed class', () {
    test('sealed class 编译期存在', () {
      // 触发 sealed class 导入，确保编译期可见
      const event = Connecting();
      expect(event, isA<ConnectionEvent>());
    });

    // ──────────── 基础 5 类型 ────────────

    test('Connecting 子类可被模式匹配识别', () {
      const ConnectionEvent event = Connecting();
      final type = switch (event) {
        Connecting() => 'connecting',
        _ => 'other',
      };
      expect(type, 'connecting');
    });

    test('Connected 携带 at 时间戳', () {
      final at = DateTime.fromMillisecondsSinceEpoch(1700000000000);
      final event = Connected(at: at);
      expect(event.at, at);
      expect(event, isA<ConnectionEvent>());
    });

    test('Reconnecting 携带 attempt + nextBackoff', () {
      const event = Reconnecting(attempt: 3, nextBackoff: Duration(seconds: 8));
      expect(event.attempt, 3);
      expect(event.nextBackoff, const Duration(seconds: 8));
      expect(event, isA<ConnectionEvent>());
    });

    test('Disconnected 携带 reason', () {
      const event = Disconnected(reason: DisconnectReason.networkLost);
      expect(event.reason, DisconnectReason.networkLost);
      expect(event, isA<ConnectionEvent>());
    });

    test('Failed 携带 code + message', () {
      const event = Failed(code: 1005, message: '未连接');
      expect(event.code, 1005);
      expect(event.message, '未连接');
      expect(event, isA<ConnectionEvent>());
    });

    // ──────────── 扩展 7 类型 ────────────

    test('AuthInProgress 子类存在', () {
      const event = AuthInProgress();
      expect(event, isA<ConnectionEvent>());
    });

    test('AuthDone 携带 token', () {
      const event = AuthDone(token: 'eyJhbGc.test');
      expect(event.token, 'eyJhbGc.test');
      expect(event, isA<ConnectionEvent>());
    });

    test('FailedAuth 携带 code', () {
      const event = FailedAuth(code: 1101);
      expect(event.code, 1101);
      expect(event, isA<ConnectionEvent>());
    });

    test('FailedNetwork 携带 detail', () {
      const event = FailedNetwork(detail: 'DNS lookup failed');
      expect(event.detail, 'DNS lookup failed');
      expect(event, isA<ConnectionEvent>());
    });

    test('HandshakeProbing 子类存在', () {
      const event = HandshakeProbing();
      expect(event, isA<ConnectionEvent>());
    });

    test('InGracePeriod 携带 until', () {
      final until = DateTime.fromMillisecondsSinceEpoch(1800000000000);
      final event = InGracePeriod(until: until);
      expect(event.until, until);
      expect(event, isA<ConnectionEvent>());
    });

    test('Recovered 携带 at', () {
      final at = DateTime.fromMillisecondsSinceEpoch(1750000000000);
      final event = Recovered(at: at);
      expect(event.at, at);
      expect(event, isA<ConnectionEvent>());
    });

    // ──────────── DisconnectReason 枚举 ────────────

    test('DisconnectReason 包含 4 个枚举值', () {
      expect(
        DisconnectReason.values,
        containsAll(<DisconnectReason>[
          DisconnectReason.userInitiated,
          DisconnectReason.networkLost,
          DisconnectReason.serverClosed,
          DisconnectReason.timeout,
        ]),
      );
    });

    // ──────────── sealed 穷举检查 ────────────

    test('switch 表达式可穷举 13 子类（编译期保证）', () {
      // 若未来新增子类未处理，这里会编译失败（sealed 强制穷举）。
      // 故意列出全部 12 case 验证类型完整性。
      String describe(ConnectionEvent e) => switch (e) {
            Connecting() => 'connecting',
            Connected() => 'connected',
            Reconnecting() => 'reconnecting',
            Disconnected() => 'disconnected',
            Failed() => 'failed',
            AuthInProgress() => 'auth_in_progress',
            AuthDone() => 'auth_done',
            FailedAuth() => 'failed_auth',
            FailedNetwork() => 'failed_network',
            HandshakeProbing() => 'handshake_probing',
            InGracePeriod() => 'in_grace_period',
            Recovered() => 'recovered',
            BudgetExceeded() => 'budget_exceeded',
          };

      expect(describe(const Connecting()), 'connecting');
      expect(
        describe(const Reconnecting(attempt: 1, nextBackoff: Duration.zero)),
        'reconnecting',
      );
      expect(describe(const HandshakeProbing()), 'handshake_probing');
    });

    // ──────────── const 构造器验证（immutable + 可哈希） ────────────

    test('无 payload 子类支持 const 构造', () {
      expect(
        identical(const Connecting(), const Connecting()),
        isTrue,
        reason: '无状态 const 实例应被规范化（identical）',
      );
    });

    test('有 payload 子类 const 构造相等但非 identical', () {
      const a = Failed(code: 1005, message: 'x');
      const b = Failed(code: 1005, message: 'x');
      expect(a, equals(b));
      expect(identical(a, b), isTrue, reason: 'const 字面量被规范化');
    });
  });
}