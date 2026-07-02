import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/server_clock.dart';

void main() {
  group('ServerClock', () {
    setUp(() {
      serverClock.reset();
    });

    test('未同步时:nowMs() == DateTime.now().millisecondsSinceEpoch', () {
      final before = DateTime.now().millisecondsSinceEpoch;
      final got = serverClock.nowMs();
      final after = DateTime.now().millisecondsSinceEpoch;
      expect(got, greaterThanOrEqualTo(before));
      expect(got, lessThanOrEqualTo(after));
      expect(serverClock.isSynced, isFalse);
      expect(serverClock.offsetMs, equals(0));
    });

    test('无 RTT 信息同步:offset = serverNow - receivedAt', () {
      final sentReceived = 1000; // 假设 receivedAt 时刻
      // 模拟服务端领先客户端 5000ms
      serverClock.recordServerNow(sentReceived + 5000, receivedAtClientMs: sentReceived);

      expect(serverClock.isSynced, isTrue);
      expect(serverClock.offsetMs, equals(5000));

      // nowMs() = 客户端时间 + 5000
      final before = DateTime.now().millisecondsSinceEpoch;
      final got = serverClock.nowMs();
      final after = DateTime.now().millisecondsSinceEpoch;
      // got 应当比客户端时间大 5000
      expect(got - before, greaterThanOrEqualTo(4990));
      expect(got - after, lessThanOrEqualTo(5010));
    });

    test('有 RTT 信息同步:offset 含 rtt/2 修正', () {
      final sentAt = 1000;
      final rtt = 200; // 单次 RPC 耗时 200ms
      final receivedAt = sentAt + rtt;
      // 服务端发出响应时的 serverNow = 6000
      // 响应在路上又飞了 rtt/2 = 100ms,客户端 receivedAt 时刻服务端真实时间 ≈ 6100
      // clientAtServerNow = receivedAt + rtt/2 = 1200 + 100 = 1300
      // offset = 6000 - 1300 = 4700
      serverClock.recordServerNow(
        6000,
        sentAtClientMs: sentAt,
        receivedAtClientMs: receivedAt,
      );

      expect(serverClock.offsetMs, equals(4700));
    });

    test('异常 RTT (>= 60s) 退化为无 RTT 校准', () {
      final sentAt = 1000;
      final receivedAt = 70000; // RTT = 69000ms 异常
      serverClock.recordServerNow(
        5000,
        sentAtClientMs: sentAt,
        receivedAtClientMs: receivedAt,
      );

      // 退化为 receivedAt 做 anchor,offset = 5000 - 70000 = -65000
      expect(serverClock.offsetMs, equals(-65000));
    });

    test('多次同步:syncCount 累加,offset 取最新一次', () {
      serverClock.recordServerNow(5000, receivedAtClientMs: 1000);
      expect(serverClock.offsetMs, equals(4000));
      expect(serverClock.syncCount, equals(1));

      serverClock.recordServerNow(8000, receivedAtClientMs: 4000);
      expect(serverClock.offsetMs, equals(4000)); // 仍是 4000
      expect(serverClock.syncCount, equals(2));
    });

    test('msSinceLastSync 单调递增', () async {
      serverClock.recordServerNow(5000, receivedAtClientMs: 1000);
      final a = serverClock.msSinceLastSync;
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final b = serverClock.msSinceLastSync;
      expect(b, greaterThan(a));
    });
  });
}
