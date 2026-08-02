/// ExternalQueryMiddleware 单测（EXTERNAL-06）。
///
/// 验证：缓存命中/过期、限流（60/min/服务）、超时（15s）、取消。
/// 手动 Fake Provider（可注入 Completer 控制超时、计数调用次数、抛异常），禁 mockito。
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/error/app_exceptions.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_error_code.dart';
import 'package:nebula_flutter/core/services/llm/core/skill_context_deps.dart';
import 'package:nebula_flutter/core/services/llm/external/external_query_middleware.dart';
import 'package:nebula_flutter/core/services/llm/external/external_query_provider.dart';

/// 手动 Fake ExternalQueryProvider：计数调用次数、可控制超时/抛异常。
class _FakeExternalQueryProvider implements ExternalQueryProvider {
  int queryCallCount = 0;
  Completer<ExternalQueryResult>? _pendingCompleter;
  bool throwOnCall = false;
  Exception? throwError;

  @override
  String get id => 'fake';

  @override
  String get name => 'Fake';

  @override
  String get category => 'external';

  @override
  ExternalQueryMode get mode => ExternalQueryMode.nebula;

  @override
  Future<ExternalQueryResult> query(String serviceId, Map<String, dynamic> params) async {
    queryCallCount++;
    if (throwOnCall) {
      throw throwError ?? const NetworkException('provider error', code: 1000);
    }
    if (_pendingCompleter != null) {
      // 只挂起一次：取出后清空，后续查询正常返回（模拟单次慢请求）。
      final c = _pendingCompleter!;
      _pendingCompleter = null;
      return c.future;
    }
    return ExternalQueryResult(
      formatted: 'result-$serviceId-${jsonEncode(params)}',
      items: const [],
    );
  }

  /// 挂起下一次 query，返回 Completer 供测试手动完成（模拟单次慢请求）。
  Completer<ExternalQueryResult> hangNextQuery() {
    _pendingCompleter = Completer<ExternalQueryResult>();
    return _pendingCompleter!;
  }

  @override
  Future<TestResult> healthCheck() async => const TestResult(ok: true, latency: Duration.zero);
}

/// 已取消的 CancellationToken。
class _CanceledToken implements CancellationToken {
  @override
  bool get isCanceled => true;

  @override
  void throwIfCanceled() => throw StateError('canceled');
}

/// 未取消的 CancellationToken。
class _ActiveToken implements CancellationToken {
  @override
  bool get isCanceled => false;

  @override
  void throwIfCanceled() {}
}

void main() {
  group('ExternalQueryMiddleware 缓存', () {
    test('相同 serviceId+params 两次 call，第二次命中缓存，Provider.query 只调一次', () async {
      final provider = _FakeExternalQueryProvider();
      final middleware = ExternalQueryMiddleware(provider);

      final params = {'query': 'flutter'};
      final r1 = await middleware.call('web_search', params);
      final r2 = await middleware.call('web_search', params);

      expect(provider.queryCallCount, 1);
      expect(r1.formatted, r2.formatted);
    });

    test('缓存 key 含 serviceId + params（不同 params 不命中）', () async {
      final provider = _FakeExternalQueryProvider();
      final middleware = ExternalQueryMiddleware(provider);

      await middleware.call('web_search', {'query': 'flutter'});
      await middleware.call('web_search', {'query': 'dart'});

      expect(provider.queryCallCount, 2);
    });

    test('不同 serviceId 不命中缓存', () async {
      final provider = _FakeExternalQueryProvider();
      final middleware = ExternalQueryMiddleware(provider);

      await middleware.call('web_search', {'query': 'flutter'});
      await middleware.call('weather', {'city': '北京'});

      expect(provider.queryCallCount, 2);
    });

    test('缓存过期（TTL 5min）后再次 call 重新调 Provider', () async {
      final provider = _FakeExternalQueryProvider();
      final middleware = ExternalQueryMiddleware(
        provider,
        cacheTtl: const Duration(milliseconds: 10),
      );

      final r1 = await middleware.call('web_search', {'query': 'x'});
      // 等 TTL 过期
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final r2 = await middleware.call('web_search', {'query': 'x'});

      expect(provider.queryCallCount, 2);
      expect(r1.formatted, r2.formatted);
    });
  });

  group('ExternalQueryMiddleware 限流', () {
    test('超 60 次/分钟 抛 RateLimitException', () async {
      final provider = _FakeExternalQueryProvider();
      final middleware = ExternalQueryMiddleware(
        provider,
        rateLimitPerMinute: 3, // 测试用 3 次/分钟
      );

      // 前 3 次成功
      for (var i = 0; i < 3; i++) {
        await middleware.call('web_search', {'query': 'q$i'});
      }
      // 第 4 次应抛 RateLimitException
      await expectLater(
        middleware.call('web_search', {'query': 'q3'}),
        throwsA(isA<RateLimitException>()),
      );
    });
  });

  group('ExternalQueryMiddleware 超时', () {
    test('Provider.query 超 15s 抛 NetworkException(requestTimeout)', () async {
      final provider = _FakeExternalQueryProvider();
      final middleware = ExternalQueryMiddleware(
        provider,
        timeout: const Duration(milliseconds: 100),
      );

      // 挂起 Provider.query 模拟慢请求
      provider.hangNextQuery();

      await expectLater(
        middleware.call('web_search', {'query': 'slow'}),
        throwsA(
          isA<NetworkException>().having(
            (e) => e.code,
            'code',
            GrpcErrorCode.requestTimeout,
          ),
        ),
      );
    });
  });

  group('ExternalQueryMiddleware 取消', () {
    test('已取消 token 不调 Provider.query，直接抛取消异常', () async {
      final provider = _FakeExternalQueryProvider();
      final middleware = ExternalQueryMiddleware(provider);

      await expectLater(
        middleware.call(
          'web_search',
          {'query': 'x'},
          cancelToken: _CanceledToken(),
        ),
        throwsStateError,
      );
      expect(provider.queryCallCount, 0);
    });

    test('未取消 token 正常执行', () async {
      final provider = _FakeExternalQueryProvider();
      final middleware = ExternalQueryMiddleware(provider);

      final result = await middleware.call(
        'web_search',
        {'query': 'ok'},
        cancelToken: _ActiveToken(),
      );

      expect(result.formatted, isNotEmpty);
      expect(provider.queryCallCount, 1);
    });
  });

  group('ExternalQueryMiddleware implements ExternalQueryProvider', () {
    test('query() 委托 call()，相同 params 二次 query 命中缓存，Provider.query 只调一次', () async {
      final provider = _FakeExternalQueryProvider();
      final middleware = ExternalQueryMiddleware(provider);

      final params = {'query': 'flutter'};
      final r1 = await middleware.query('web_search', params);
      final r2 = await middleware.query('web_search', params);

      expect(provider.queryCallCount, 1, reason: 'query() 应复用 call() 缓存保护');
      expect(r1.formatted, r2.formatted);
    });

    test('query() 超限抛 RateLimitException（继承限流保护）', () async {
      final provider = _FakeExternalQueryProvider();
      final middleware = ExternalQueryMiddleware(
        provider,
        rateLimitPerMinute: 2, // 测试用 2 次/分钟
      );

      await middleware.query('web_search', {'query': 'q0'});
      await middleware.query('web_search', {'query': 'q1'});
      // 第 3 次应抛 RateLimitException
      await expectLater(
        middleware.query('web_search', {'query': 'q2'}),
        throwsA(isA<RateLimitException>()),
      );
    });

    test('query() 超时抛 NetworkException(requestTimeout)（继承超时保护）', () async {
      final provider = _FakeExternalQueryProvider();
      final middleware = ExternalQueryMiddleware(
        provider,
        timeout: const Duration(milliseconds: 100),
      );

      provider.hangNextQuery(); // 挂起模拟慢请求

      await expectLater(
        middleware.query('web_search', {'query': 'slow'}),
        throwsA(
          isA<NetworkException>().having(
            (e) => e.code,
            'code',
            GrpcErrorCode.requestTimeout,
          ),
        ),
      );
    });

    test('query() 已取消 token 不调裸 Provider（继承取消保护）', () async {
      final provider = _FakeExternalQueryProvider();
      final middleware = ExternalQueryMiddleware(provider);

      await expectLater(
        middleware.call('web_search', {'query': 'x'}, cancelToken: _CanceledToken()),
        throwsStateError,
      );
      expect(provider.queryCallCount, 0);
    });

    test('query() 后 id/name/category/mode/healthCheck 透传自被包裹 provider', () async {
      final provider = _FakeExternalQueryProvider();
      final middleware = ExternalQueryMiddleware(provider);

      expect(middleware.id, provider.id);
      expect(middleware.name, provider.name);
      expect(middleware.category, provider.category);
      expect(middleware.mode, provider.mode);

      final health = await middleware.healthCheck();
      expect(health.ok, isTrue);
    });
  });

  group('ExternalQueryMiddleware 缓存 key 规范化 (WR-04)', () {
    test('插入序不同但逻辑等价的 params 命中同一缓存，Provider.query 只调一次', () async {
      final provider = _FakeExternalQueryProvider();
      final middleware = ExternalQueryMiddleware(provider);

      final r1 = await middleware.call('web_search', {'a': 1, 'b': 2});
      final r2 = await middleware.call('web_search', {'b': 2, 'a': 1});

      expect(provider.queryCallCount, 1, reason: '插入序无关的等价 params 应命中同一缓存 key');
      expect(r1.formatted, r2.formatted);
    });

    test('嵌套 map 递归规范化 (IN-04)：内层插入序不同也命中同一缓存', () async {
      final provider = _FakeExternalQueryProvider();
      final middleware = ExternalQueryMiddleware(provider);

      final r1 = await middleware.call(
        'web_search',
        {'query': 'x', 'filter': {'a': 1, 'b': 2}},
      );
      final r2 = await middleware.call(
        'web_search',
        {'query': 'x', 'filter': {'b': 2, 'a': 1}},
      );

      expect(provider.queryCallCount, 1, reason: '嵌套 map 应按 key 递归排序，插入序不敏感');
      expect(r1.formatted, r2.formatted);
    });
  });

  group('ExternalQueryMiddleware 安全硬化 (WR-02/IN-01/IN-02/WR-06)', () {
    test('WR-02: 不同 identity 不共享缓存（跨用户隔离，T-09-02）', () async {
      final provider = _FakeExternalQueryProvider();
      final mwA = ExternalQueryMiddleware(provider, identity: 'user-A');
      final mwB = ExternalQueryMiddleware(provider, identity: 'user-B');

      await mwA.call('web_search', {'query': 'x'});
      await mwB.call('web_search', {'query': 'x'});

      expect(provider.queryCallCount, 2,
          reason: '不同 identity 的缓存 key 应隔离，不可共享命中');
    });

    test('WR-02: 相同 identity 复用同一缓存', () async {
      final provider = _FakeExternalQueryProvider();
      final mwA = ExternalQueryMiddleware(provider, identity: 'user-A');

      await mwA.call('web_search', {'query': 'x'});
      await mwA.call('web_search', {'query': 'x'});

      expect(provider.queryCallCount, 1, reason: '同 identity 应命中同一缓存');
    });

    test('IN-06: identity 实际参与缓存 key / 限流桶 key 构造（非仅实例隔离）', () {
      final mwA = ExternalQueryMiddleware(_FakeExternalQueryProvider(), identity: 'user-A');
      final mwB = ExternalQueryMiddleware(_FakeExternalQueryProvider(), identity: 'user-B');

      // 同一 serviceId + 同一 params，不同 identity 的缓存 key 必须不同
      expect(
        mwA.debugCacheKey('web_search', {'query': 'x'}),
        isNot(mwB.debugCacheKey('web_search', {'query': 'x'})),
        reason: 'identity 不同 ⇒ 缓存 key 不同，跨用户隔离来自 identity 而非实例隔离',
      );
      // identity 相同的两个实例 key 一致（证明 key 由 identity+serviceId+params 决定）
      final mwA2 = ExternalQueryMiddleware(_FakeExternalQueryProvider(), identity: 'user-A');
      expect(
        mwA.debugCacheKey('web_search', {'query': 'x'}),
        mwA2.debugCacheKey('web_search', {'query': 'x'}),
        reason: '相同 identity ⇒ 缓存 key 一致',
      );
      // 限流桶 key 同样含 identity
      expect(
        mwA.debugBucketKey('web_search'),
        isNot(mwB.debugBucketKey('web_search')),
        reason: 'identity 不同 ⇒ 限流桶 key 不同',
      );
    });

    test('WR-02: identity 参与限流桶隔离（不同用户各自独立配额）', () async {
      final provider = _FakeExternalQueryProvider();
      final mwA = ExternalQueryMiddleware(provider, identity: 'user-A', rateLimitPerMinute: 2);
      final mwB = ExternalQueryMiddleware(provider, identity: 'user-B', rateLimitPerMinute: 2);

      // user-A 用满 2 次配额
      await mwA.call('web_search', {'query': 'a0'});
      await mwA.call('web_search', {'query': 'a1'});
      // user-B 仍可调用（配额独立）
      await mwB.call('web_search', {'query': 'b0'});
      expect(provider.queryCallCount, 3, reason: 'user-B 不应被 user-A 的配额限制');
    });

    test('IN-01: 超限时 retryAfter 与实际窗口一致（60s）', () async {
      final provider = _FakeExternalQueryProvider();
      final middleware = ExternalQueryMiddleware(
        provider,
        rateLimitPerMinute: 2,
      );

      await middleware.call('web_search', {'query': 'a'});
      await middleware.call('web_search', {'query': 'b'});
      try {
        await middleware.call('web_search', {'query': 'c'});
        fail('应抛 RateLimitException');
      } on RateLimitException catch (e) {
        expect(e.retryAfter, const Duration(seconds: 60),
            reason: 'retryAfter 应与滑动窗口 60s 一致（IN-01）');
      }
    });

    test('IN-02: 缓存超 maxEntries 容量上限时驱逐最旧条目', () async {
      final provider = _FakeExternalQueryProvider();
      final middleware = ExternalQueryMiddleware(provider, maxEntries: 2);

      // 写 3 个不同 key，第 3 个触发容量上限，驱逐最旧的
      await middleware.call('web_search', {'query': 'k1'});
      await middleware.call('web_search', {'query': 'k2'});
      await middleware.call('web_search', {'query': 'k3'});

      // k1 已被驱逐 → 再次查询 k1 应重新调 Provider
      await middleware.call('web_search', {'query': 'k1'});
      // k1 首次 + k2 + k3 + k1 重查 = 4 次；若 k1 未驱逐则缓存命中为 3 次
      expect(provider.queryCallCount, 4, reason: 'k1 应已被容量上限驱逐，重查需调 Provider');
    });

    test('WR-06: 超时查询不消耗成功配额（超时后再调不立即限流）', () async {
      final provider = _FakeExternalQueryProvider();
      final middleware = ExternalQueryMiddleware(
        provider,
        rateLimitPerMinute: 2,
        timeout: const Duration(milliseconds: 100),
      );

      // 第 1 次挂起 → 超时（不消耗配额）
      provider.hangNextQuery();
      await expectLater(
        middleware.call('web_search', {'query': 'slow'}),
        throwsA(isA<NetworkException>()),
      );

      // 超时后仍可正常调用 2 次（配额未被超时消耗）
      await middleware.call('web_search', {'query': 'ok1'});
      await middleware.call('web_search', {'query': 'ok2'});
      // 第 3 次成功调用才超限
      await expectLater(
        middleware.call('web_search', {'query': 'ok3'}),
        throwsA(isA<RateLimitException>()),
      );
    });

    test('WR-06: Provider 抛异常不消耗成功配额（失败后再调不立即限流）', () async {
      final provider = _FakeExternalQueryProvider();
      final middleware = ExternalQueryMiddleware(
        provider,
        rateLimitPerMinute: 1,
      );

      // 第 1 次抛错（不消耗配额）
      provider.throwOnCall = true;
      await expectLater(
        middleware.call('web_search', {'query': 'err'}),
        throwsA(isA<NetworkException>()),
      );

      // 失败后重置，仍可成功调用 1 次（配额未被失败消耗）
      provider.throwOnCall = false;
      await middleware.call('web_search', {'query': 'ok'});
      // 下一次才超限
      await expectLater(
        middleware.call('web_search', {'query': 'ok2'}),
        throwsA(isA<RateLimitException>()),
      );
    });
  });
}
