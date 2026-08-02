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
      return _pendingCompleter!.future;
    }
    return ExternalQueryResult(
      formatted: 'result-$serviceId-${jsonEncode(params)}',
      items: const [],
    );
  }

  /// 挂起下一次 query，返回 Completer 供测试手动完成（模拟慢请求）。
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
  });
}
