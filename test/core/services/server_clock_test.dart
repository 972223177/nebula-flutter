import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/server_clock.dart';

void main() {
  group('ServerClock - 基础同步', () {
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
      expect(serverClock.sampleCount, equals(0));
    });

    test('无 RTT 信息同步:offset = serverNow - receivedAt', () {
      const sentReceived = 1000; // 假设 receivedAt 时刻
      // 模拟服务端领先客户端 5000ms
      serverClock.recordServerNow(
        sentReceived + 5000,
        receivedAtClientMs: sentReceived,
      );

      expect(serverClock.isSynced, isTrue);
      expect(serverClock.offsetMs, equals(5000));
      expect(serverClock.sampleCount, equals(1));

      // nowMs() = 客户端时间 + 5000
      final before = DateTime.now().millisecondsSinceEpoch;
      final got = serverClock.nowMs();
      final after = DateTime.now().millisecondsSinceEpoch;
      expect(got - before, greaterThanOrEqualTo(4990));
      expect(got - after, lessThanOrEqualTo(5010));
    });

    test('有 RTT 信息同步:offset 含 rtt/2 修正', () {
      const sentAt = 1000;
      const rtt = 200; // 单次 RPC 耗时 200ms
      const receivedAt = sentAt + rtt;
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
      const sentAt = 1000;
      const receivedAt = 70000; // RTT = 69000ms 异常
      serverClock.recordServerNow(
        5000,
        sentAtClientMs: sentAt,
        receivedAtClientMs: receivedAt,
      );

      // 退化为 receivedAt 做 anchor,offset = 5000 - 70000 = -65000
      expect(serverClock.offsetMs, equals(-65000));
    });
  });

  group('ServerClock - 滑动窗口', () {
    setUp(() {
      serverClock.reset();
    });

    test('多样本加权:最新样本权重最高', () {
      // 同步 3 次,offset 分别为 100, 200, 300
      serverClock.recordServerNow(1100, receivedAtClientMs: 1000);
      serverClock.recordServerNow(2200, receivedAtClientMs: 2000);
      serverClock.recordServerNow(3300, receivedAtClientMs: 3000);

      expect(serverClock.sampleCount, equals(3));
      // 指数加权:300 * 0.5 + 200 * 0.25 + 100 * 0.125,权重和 = 0.875
      // 加权平均 = (150 + 50 + 12.5) / 0.875 = 212.5 / 0.875 ≈ 242.857,约 243
      expect(serverClock.offsetMs, equals(243));
      expect(serverClock.syncCount, equals(3));
    });

    test('窗口满后 FIFO 淘汰最旧样本', () {
      // 同步 kMaxSamples + 2 = 10 次,offset 递增 1ms
      for (int i = 1; i <= 10; i++) {
        serverClock.recordServerNow(1000 + i, receivedAtClientMs: 1000);
      }

      // 窗口只保留最近 8 个(i=3..10,即 offset 3..10)
      expect(serverClock.sampleCount, equals(kMaxSamples));
      expect(serverClock.syncCount, equals(10));

      // 加权平均(只考虑 offset 3..10):最近 = 10,权重 0.5
      // weightedSum = 10*0.5 + 9*0.25 + 8*0.125 + 7*0.0625 + 6*0.03125 + 5*0.015625 + 4*0.0078125 + 3*0.00390625
      // weightSum = 0.5 + 0.25 + 0.125 + 0.0625 + 0.03125 + 0.015625 + 0.0078125 + 0.00390625 = 0.99609375
      // weightedOffset ≈ 9.03,约 9
      expect(serverClock.offsetMs, equals(9));
    });

    test('单次异常大 offset 不影响最终 offset', () {
      // 正常:offset = 100
      serverClock.recordServerNow(1100, receivedAtClientMs: 1000);
      // 异常:offset 远超 24h,会被丢弃
      serverClock.recordServerNow(90000000000, receivedAtClientMs: 1000);
      // 正常:offset = 200
      serverClock.recordServerNow(2200, receivedAtClientMs: 2000);

      // 异常样本不入队列,只有 2 个样本:100, 200
      // 加权:200 * 0.5 + 100 * 0.25, weightSum = 0.75
      // = (100 + 25) / 0.75 = 125 / 0.75 ≈ 166.67,约 167
      expect(serverClock.sampleCount, equals(2));
      expect(serverClock.offsetMs, equals(167));
    });

    test('低 RTT 样本比高 RTT 样本权重更高', () {
      // 样本1:RTT 很大(500ms),offset=550
      serverClock.recordServerNow(
        1300,
        sentAtClientMs: 0,
        receivedAtClientMs: 500,
      );
      // 样本2:RTT 很小(100ms),offset=50
      serverClock.recordServerNow(
        1200,
        sentAtClientMs: 1000,
        receivedAtClientMs: 1100,
      );

      // minRtt=100,样本2 权重=0.5*1.0,样本1 权重=0.25*(100/500)*0.25(>2x minRtt)
      // 加权=(50*0.5 + 550*0.03125)/(0.5+0.03125) ≈ 62
      expect(serverClock.minRttMs, equals(100));
      expect(serverClock.offsetMs, equals(62));
    });

    test('无 RTT 样本退化为纯时间指数加权', () {
      // 两个无 RTT 样本,offset 100, 200
      serverClock.recordServerNow(1100, receivedAtClientMs: 1000);
      serverClock.recordServerNow(2200, receivedAtClientMs: 2000);
      expect(serverClock.minRttMs, isNull);
      expect(serverClock.avgRttMs, isNull);
      expect(serverClock.offsetMs, equals(167));
    });

    test('极端 RTT 仍计入样本(退化为无 RTT anchor)', () {
      // RTT 超限会退化为 receivedAt 锚点,但仍计算 offset 并入样本
      serverClock.recordServerNow(
        5000,
        sentAtClientMs: 1000,
        receivedAtClientMs: 70000, // RTT = 69s
      );
      // offset = 5000 - 70000 = -65000
      expect(serverClock.sampleCount, equals(1));
      expect(serverClock.offsetMs, equals(-65000));
    });
  });

  group('ServerClock - 离线时长检测', () {
    setUp(() {
      serverClock.reset();
    });

    test('离线 < 10min:样本保留', () {
      // 第一次同步
      serverClock.recordServerNow(1100, receivedAtClientMs: 1000);
      // 立即第二次(实际场景中,正常间隔是几秒~几十秒)
      serverClock.recordServerNow(2200, receivedAtClientMs: 2000);
      expect(serverClock.sampleCount, equals(2));
    });

    test('异常大 offset 仍更新 _lastSyncAtClientMs(避免持续重置)', () {
      // 第一次:正常
      serverClock.recordServerNow(1100, receivedAtClientMs: 1000);
      // 第二次:异常大 offset,被丢弃
      serverClock.recordServerNow(90000000000, receivedAtClientMs: 1000);
      // 验证:lastServerNow 已更新(代表"被尝试同步过")
      expect(serverClock.lastServerNow, equals(90000000000));
      // 样本仍只有 1 个(异常被丢弃)
      expect(serverClock.sampleCount, equals(1));
    });

    test('msSinceLastSync 单调递增', () async {
      serverClock.recordServerNow(5000, receivedAtClientMs: 1000);
      final a = serverClock.msSinceLastSync;
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final b = serverClock.msSinceLastSync;
      expect(b, greaterThan(a));
    });

    test('reset 全部清空', () {
      serverClock.recordServerNow(1100, receivedAtClientMs: 1000);
      serverClock.recordServerNow(2200, receivedAtClientMs: 2000);
      expect(serverClock.sampleCount, equals(2));

      serverClock.reset();
      expect(serverClock.sampleCount, equals(0));
      expect(serverClock.isSynced, isFalse);
      expect(serverClock.offsetMs, equals(0));
      expect(serverClock.syncCount, equals(0));
    });
  });

  group('ServerClock - 抗异常场景', () {
    setUp(() {
      serverClock.reset();
    });

    test('offset = 0(客户端与服务端时钟完全一致)正常入样本', () {
      // 模拟 offset = 0:serverNow == receivedAt
      serverClock.recordServerNow(1000, receivedAtClientMs: 1000);
      expect(serverClock.sampleCount, equals(1));
      expect(serverClock.offsetMs, equals(0));
    });

    test('连续多次异常 offset(全部丢弃)不破坏 isSynced 状态', () {
      // 异常 offset 入参:offset = 90000000000 远超 kMaxOffsetAbsMs
      serverClock.recordServerNow(90000000000, receivedAtClientMs: 1000);
      serverClock.recordServerNow(90000000000, receivedAtClientMs: 1000);
      serverClock.recordServerNow(90000000000, receivedAtClientMs: 1000);
      // 全部被丢弃,样本队列空
      expect(serverClock.sampleCount, equals(0));
      // 但 lastServerNow 被更新 → isSynced 仍 true
      expect(serverClock.isSynced, isTrue);
      // offsetMs 退化为 0
      expect(serverClock.offsetMs, equals(0));
    });

    test('单次同步的 syncCount = 1,即使样本被丢弃', () {
      // 异常 offset
      serverClock.recordServerNow(90000000000, receivedAtClientMs: 1000);
      expect(serverClock.syncCount, equals(1));
    });
  });
}
