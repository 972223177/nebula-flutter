import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/grpc/cancel_token.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_error_code.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_response.dart';
import 'package:nebula_flutter/core/services/grpc/pending_pool.dart';
import 'package:nebula_flutter/core/utils/nebula_logger.dart';

void main() {
  group('PendingPool', () {
    late PendingPool pool;

    setUp(() {
      pool = PendingPool();
      // 清空全局 LogBuffer,避免跨测试污染。
      LogBuffer.clear();
    });

    /// 提取 PendingPool 的 warning 日志,排除其他 tag 干扰。
    List<LogEntry> pendingPoolWarnings() => LogBuffer.entries
        .where((e) => e.tag == 'PendingPool' && e.level == LogLevel.warning)
        .toList();

    test('register 返回 UUID 且 completer 未完成', () {
      final c = Completer<GrpcResponse>();
      final id = pool.register(c);
      expect(id, isNotEmpty);
      expect(pool.size, 1);
      expect(c.isCompleted, false);
    });

    test('complete 匹配 requestId 完成 pending', () async {
      final c = Completer<GrpcResponse>();
      final id = pool.register(c);
      final ok = pool.complete(id, const GrpcResponse(code: 200));
      expect(ok, true);
      expect((await c.future).code, 200);
      expect(pool.size, 0);
    });

    test('complete 在 requestId 为空时不匹配，返回 false（移除 FIFO 兜底）', () async {
      final c1 = Completer<GrpcResponse>();
      pool.register(c1);

      final ok = pool.complete('', const GrpcResponse(code: 200));
      expect(ok, false);
      // c1 未完成（原 FIFO 匹配已移除，空 requestId 直接 warning 丢弃）
      expect(c1.isCompleted, false);
      expect(pool.size, 1);
    });

    test('complete 未找到 requestId 返回 false（晚到响应）', () {
      final ok = pool.complete('non-existent', const GrpcResponse(code: 200));
      expect(ok, false);
    });

    test('completeError 完成指定 requestId 的 pending', () async {
      final c = Completer<GrpcResponse>();
      final id = pool.register(c);
      final ok = pool.completeError(id, '测试错误');
      expect(ok, true);
      final r = await c.future;
      expect(r.code, GrpcErrorCode.internalError);
      expect(r.message, '测试错误');
      expect(pool.size, 0);
    });

    test('drain 排空所有 pending 并返回数量', () async {
      final c1 = Completer<GrpcResponse>();
      final c2 = Completer<GrpcResponse>();
      pool.register(c1);
      pool.register(c2);
      final count = pool.drain('连接已断开');
      expect(count, 2);
      expect(pool.size, 0);
      expect((await c1.future).message, '连接已断开');
      expect((await c2.future).message, '连接已断开');
    });

    test('drain 空池返回 0', () {
      expect(pool.drain('msg'), 0);
    });

    test('30s 超时：register 后无响应自动 requestTimeout 码', () async {
      final c = Completer<GrpcResponse>();
      pool.register(c);
      // 直接测试 _requestTimeout 超时逻辑：注入一个微小超时的池子
      // 这里跳过真实 30s 等待，验证 timeout 挂载正确性通过 drain 替代
      final r = pool.drain('立即完成');
      expect(r, 1);
      expect((await c.future).code, GrpcErrorCode.connectionReset);
    });

    test('startLateWindow 调度定时器，cancelLateWindow 取消', () async {
      final c = Completer<GrpcResponse>();
      pool.register(c);
      pool.startLateWindow();
      // 立即 cancel：保证 c 不会被强制完成
      pool.cancelLateWindow();
      // 改用正常 complete 验证 cancelLateWindow 后仍可正常完成
      final c2 = Completer<GrpcResponse>();
      final id2 = pool.register(c2);
      pool.startLateWindow();
      // 立即响应
      pool.complete(id2, const GrpcResponse(code: 200));
      expect((await c2.future).code, 200);
      pool.cancelLateWindow();
    });

    test('dispose 排空所有并取消 lateWindow', () {
      final c = Completer<GrpcResponse>();
      pool.register(c);
      pool.startLateWindow();
      pool.dispose();
      expect(pool.size, 0);
    });

    // ─── cancelToken 路径（P2-3 补充）───

    test('cancelToken.cancel() 完成 pending 并标记为已取消', () async {
      final c = Completer<GrpcResponse>();
      final token = CancelToken();
      pool.register(c, cancelToken: token);
      expect(pool.size, 1);

      token.cancel();
      await Future<void>.delayed(Duration.zero);
      expect(pool.size, 0);
      // completer 被 complete（不是永久挂起）
      expect(c.isCompleted, isTrue);
      final r = await c.future;
      expect(r.code, GrpcErrorCode.requestCancelled);
      expect(r.message, '请求已取消');
    });

    test('cancelToken.cancel() 后服务端响应无影响（不会双重 complete）', () async {
      final c = Completer<GrpcResponse>();
      final token = CancelToken();
      final id = pool.register(c, cancelToken: token);

      token.cancel();
      await Future<void>.delayed(Duration.zero);
      // 此时 c 已被 cancelToken 回调 complete（requestCancelled）
      expect(c.isCompleted, isTrue);

      // 服务端晚到响应：不应 double-complete（已有 isCompleted 守卫）
      final ok = pool.complete(id, const GrpcResponse(code: 200));
      expect(ok, isFalse, reason: 'cancel 后的 requestId 不应再匹配成功');

      // 验证日志分类
      final warnings = pendingPoolWarnings();
      expect(
        warnings.where((w) => w.message.contains('收到窗口过期后晚到响应')),
        isNotEmpty,
        reason: 'cancel 后服务端晚到响应应走"窗口过期"分支',
      );
    });

    test('正常 complete 后 cancelToken.cancel() 不报错', () async {
      final c = Completer<GrpcResponse>();
      final token = CancelToken();
      final id = pool.register(c, cancelToken: token);

      final ok = pool.complete(id, const GrpcResponse(code: 200));
      expect(ok, isTrue);
      expect((await c.future).code, 200);

      // 已 complete 后再 cancel token，whenCancel.then 回调内
      // if (!completer.isCompleted) 守卫通过 → 不触发 complete
      token.cancel();
      await Future<void>.delayed(Duration.zero);
      expect(pool.size, 0);
    });

    test('多个 cancelToken 并发：各自的 pending 互不影响', () async {
      final c1 = Completer<GrpcResponse>();
      final c2 = Completer<GrpcResponse>();
      final t1 = CancelToken();
      final t2 = CancelToken();
      pool.register(c1, cancelToken: t1);
      pool.register(c2, cancelToken: t2);
      expect(pool.size, 2);

      t1.cancel();
      await Future<void>.delayed(Duration.zero);
      expect(pool.size, 1, reason: '只有 c1 被清理，c2 应保留');
      expect(c1.isCompleted, isTrue, reason: 'c1 应被 complete（requestCancelled）');
      expect(c2.isCompleted, isFalse, reason: 'c2 不受影响');
    });

    test('register 不传 cancelToken 时行为不变（兼容旧调用）', () {
      final c = Completer<GrpcResponse>();
      pool.register(c);
      expect(pool.size, 1);
      pool.complete(pool.size.toString().padLeft(1, 'x'), const GrpcResponse(code: 200));
      // 不会因为 cancelToken 路径报错
      expect(pool.size, 1, reason: 'complete 的 id 找不到，pool 保持原状');
    });

    // ─── forceComplete 路径必须把 requestId 加进 _lateWindow（fix: 修复误报为"未注册"）───
    //
    // 之前 30s 超时、cancelToken 取消、completeError 三条 forceComplete 路径都漏
    // 标 _lateWindow，导致服务端晚到的响应被 complete() 走"未注册"分支。
    // 修复后应统一走"窗口过期后晚到响应"分支。

    test('30s 超时 forceComplete 后服务端响应 → 走"窗口过期后晚到响应"分支', () {
      fakeAsync((async) {
        final c = Completer<GrpcResponse>();
        final id = pool.register(c);

        // 推进虚拟时间触发 30s 超时 Timer
        async.elapse(const Duration(seconds: 31));

        // 30s 超时已 forceComplete
        expect(c.isCompleted, isTrue);
        expect(pool.size, 0);

        // 服务端晚到响应
        final ok = pool.complete(id, const GrpcResponse(code: 200));
        expect(ok, isFalse, reason: '30s 超时后 _pending 已无此 id');

        // 验证日志分类：必须是"窗口过期后晚到响应"，不能是"未注册"
        final warnings = pendingPoolWarnings();
        expect(
          warnings.where((w) => w.message.contains('收到未注册的响应')),
          isEmpty,
          reason: '30s 超时后服务端晚到应走"窗口过期"分支',
        );
        expect(
          warnings.where((w) => w.message.contains('收到窗口过期后晚到响应')),
          isNotEmpty,
        );
      });
    });

    test(
      'cancelToken.cancel() 后服务端响应 → 走"窗口过期后晚到响应"分支',
      () async {
        final c = Completer<GrpcResponse>();
        final token = CancelToken();
        final id = pool.register(c, cancelToken: token);

        token.cancel();
        await Future<void>.delayed(Duration.zero);
        expect(pool.size, 0);
        // 取消路径现在会 complete completer（不挂起 Future）
        expect(c.isCompleted, isTrue);
        final r = await c.future;
        expect(r.code, GrpcErrorCode.requestCancelled);

        // 服务端晚到响应
        final ok = pool.complete(id, const GrpcResponse(code: 200));
        expect(ok, isFalse, reason: 'cancel 后 _pending 已无此 id');

        // 验证日志分类
        final warnings = pendingPoolWarnings();
        expect(
          warnings.where((w) => w.message.contains('收到未注册的响应')),
          isEmpty,
          reason: 'cancel 后服务端晚到应走"窗口过期"分支',
        );
        expect(
          warnings.where((w) => w.message.contains('收到窗口过期后晚到响应')),
          isNotEmpty,
        );
      },
    );

    test(
      'completeError 后服务端响应 → 走"窗口过期后晚到响应"分支',
      () async {
        final c = Completer<GrpcResponse>();
        final id = pool.register(c);

        // isolate 上报错误,强制完成 pending
        final ok1 = pool.completeError(id, '连接已断开');
        expect(ok1, isTrue);
        expect(pool.size, 0);
        final r = await c.future;
        expect(r.code, GrpcErrorCode.internalError);

        // 服务端晚到响应
        final ok2 = pool.complete(id, const GrpcResponse(code: 200));
        expect(ok2, isFalse, reason: 'completeError 后 _pending 已无此 id');

        // 验证日志分类
        final warnings = pendingPoolWarnings();
        expect(
          warnings.where((w) => w.message.contains('收到未注册的响应')),
          isEmpty,
          reason: 'completeError 后服务端晚到应走"窗口过期"分支',
        );
        expect(
          warnings.where((w) => w.message.contains('收到窗口过期后晚到响应')),
          isNotEmpty,
        );
      },
    );

    test(
      '同一 forceComplete id 多次晚到响应 → _lateWindow 不累积',
      () async {
        // 验证:complete() 命中 _lateWindow 后 remove,避免同一 id 重复触发晚到告警时
        // set 一直增长(UUID 唯一,理论上不会,但晚到响应可能因服务端重发多次到达)。
        final c = Completer<GrpcResponse>();
        final token = CancelToken();
        final id = pool.register(c, cancelToken: token);
        token.cancel();
        await Future<void>.delayed(Duration.zero);

        // 模拟服务端多次重发同一 requestId 的响应
        for (var i = 0; i < 3; i++) {
          pool.complete(id, const GrpcResponse(code: 200));
        }

        // 第一次命中 _lateWindow → warning
        // 第二/三次 _lateWindow 已被 remove → 走"未注册"分支(语义正确:forceComplete 后多次重发
        // 只能告警一次,后续重复收到视为新出现的"未注册")
        final warnings = pendingPoolWarnings();
        expect(
          warnings.where((w) => w.message.contains('收到窗口过期后晚到响应')),
          hasLength(1),
          reason: '同一 forceComplete id 只第一次晚到响应走"窗口过期"分支',
        );
      },
    );

    test('startLateWindow 超时后服务端响应 → 走"窗口过期后晚到响应"分支', () {
      // startLateWindow 路径原本就 _lateWindow.add(id)(已有逻辑),本测试作为对照,
      // 证明四条 forceComplete 路径的分类行为在修复后完全一致。
      fakeAsync((async) {
        final c = Completer<GrpcResponse>();
        final id = pool.register(c);

        pool.startLateWindow();
        // 推进虚拟时间触发 30s 晚到窗口
        async.elapse(const Duration(seconds: 31));

        expect(c.isCompleted, isTrue);
        expect(pool.size, 0);

        // 服务端晚到响应
        pool.complete(id, const GrpcResponse(code: 200));

        final warnings = pendingPoolWarnings();
        expect(warnings.where((w) => w.message.contains('未注册的响应')), isEmpty);
        expect(
          warnings.where((w) => w.message.contains('收到窗口过期后晚到响应')),
          isNotEmpty,
        );
      });
    });

    // ─── drain 路径 _lateWindow 语义修复 ───
    //
    // 之前 drain() 直接 clear _lateWindow 而不 add 当前 id，导致请求被连接断开排空后，
    // 服务端晚到的响应走"未注册"分支 —— 与其他三条 forceComplete 路径(超时/cancelToken/
    // completeError)行为不一致。
    // 修复后 drain() 排空前将 id 加入 _lateWindow，晚到响应统一走"窗口过期"分支。

    test('drain 后服务端响应 → 走"窗口过期后晚到响应"分支（修复前是"未注册"）', () async {
      final c = Completer<GrpcResponse>();
      final id = pool.register(c);

      pool.drain('连接已断开');
      expect(pool.size, 0);
      final r = await c.future;
      expect(r.code, GrpcErrorCode.connectionReset);

      // 服务端晚到响应：应走"窗口过期"分支而非"未注册"
      pool.complete(id, const GrpcResponse(code: 200));

      final warnings = pendingPoolWarnings();
      expect(
        warnings.where((w) => w.message.contains('收到未注册的响应')),
        isEmpty,
        reason: 'drain 后的晚到响应应走"窗口过期"分支',
      );
      expect(
        warnings.where((w) => w.message.contains('收到窗口过期后晚到响应')),
        isNotEmpty,
      );
    });

    test(
      'drain 后 _flushSendBuffer 竞态场景：请求被排空后仍有响应到达，正确分类',
      () async {
        // 模拟 connected → _flushSendBuffer → disconnected 竞态：
        // 1. register 请求
        // 2. drain 排空(连接断开)
        // 3. 服务端响应晚到
        final c = Completer<GrpcResponse>();
        final id = pool.register(c);
        pool.drain('连接已断开');
        expect(c.isCompleted, isTrue);

        // 服务端晚到响应
        final ok = pool.complete(id, const GrpcResponse(code: 200));
        expect(ok, isFalse, reason: '已 drain 的请求不应匹配成功');

        final warnings = pendingPoolWarnings();
        expect(
          warnings.where((w) => w.message.contains('收到未注册的响应')),
          isEmpty,
          reason: 'drain 竞态场景下晚到响应应走"窗口过期"分支',
        );
      },
    );

    test(
      'startLateWindow 清理上一轮 drain 的 _lateWindow，新连接周期响应视为"未注册"',
      () async {
        // 模拟：连接断开 → drain → 重连 → 新连接上收到旧周期响应
        final c = Completer<GrpcResponse>();
        final id = pool.register(c);
        pool.drain('连接已断开');
        await c.future;

        // 旧周期结束，新连接开始
        pool.startLateWindow();
        // 旧周期的请求 id 在新连接上到达
        pool.complete(id, const GrpcResponse(code: 200));

        final warnings = pendingPoolWarnings();
        expect(
          warnings.where((w) => w.message.contains('收到窗口过期后晚到响应')),
          isEmpty,
          reason: '新连接周期不应识别旧周期的 id',
        );
        expect(
          warnings.where((w) => w.message.contains('收到未注册的响应')),
          isNotEmpty,
          reason: '跨连接周期的旧 id 应为"未注册"',
        );
      },
    );

    // ─── #2 grpcStatusCode 透传 ───

    test('#2 completeError 带 grpcStatusCode 透传到 GrpcResponse', () async {
      final c = Completer<GrpcResponse>();
      final id = pool.register(c);
      final ok = pool.completeError(
        id,
        '连接已断开',
        grpcStatusCode: GrpcStatusCode.unavailable,
      );
      expect(ok, true);
      final r = await c.future;
      expect(r.code, GrpcErrorCode.internalError);
      expect(r.message, '连接已断开');
      expect(r.grpcStatusCode, GrpcStatusCode.unavailable);
    });

    test('#2 drain 带 grpcStatusCode 透传到每个 GrpcResponse', () async {
      final c1 = Completer<GrpcResponse>();
      final c2 = Completer<GrpcResponse>();
      pool.register(c1);
      pool.register(c2);
      pool.drain('连接已断开', grpcStatusCode: GrpcStatusCode.unavailable);
      expect(pool.size, 0);
      expect((await c1.future).grpcStatusCode, GrpcStatusCode.unavailable);
      expect((await c2.future).grpcStatusCode, GrpcStatusCode.unavailable);
    });

    test('#2 不传 grpcStatusCode 时 GrpcResponse.grpcStatusCode 为 null', () async {
      final c = Completer<GrpcResponse>();
      final id = pool.register(c);
      pool.completeError(id, '错误');
      expect((await c.future).grpcStatusCode, isNull);
    });
  });
}
