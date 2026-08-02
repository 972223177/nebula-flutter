/// ExternalQueryMiddleware：缓存 + 限流 + 超时 + 取消（EXTERNAL-06）。
///
/// 包裹 [ExternalQueryProvider] 上层，为外部查询提供：
/// - **缓存**：相同 serviceId+params 命中进程内缓存（TTL 5min，key 含 serviceId+params）
/// - **限流**：60 次/分钟/服务（超限抛 [RateLimitException]）
/// - **超时**：15s 未完成抛 [NetworkException]（code = requestTimeout）
/// - **取消**：调用前检查 [CancellationToken.throwIfCanceled]
///
/// 复用既有异常原语（[RateLimitException] / [NetworkException]），**不新建异常类型**。
library;

import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:nebula_flutter/core/error/app_exceptions.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_error_code.dart';
import 'package:nebula_flutter/core/services/llm/core/skill_context_deps.dart'
    show CancellationToken;
import 'package:nebula_flutter/core/services/llm/external/external_query_provider.dart';

/// 缓存条目。
class _CacheEntry {
  final ExternalQueryResult result;
  final DateTime timestamp;

  _CacheEntry(this.result, this.timestamp);
}

/// 限流桶（滑动窗口）。
class _RateBucket {
  final List<DateTime> _calls = [];

  /// 记录一次调用。
  void record() => _calls.add(DateTime.now());

  /// 检查是否超限（清理过期窗口后判断）。
  bool isLimited(int limitPerMinute, {DateTime? now}) {
    final t = now ?? DateTime.now();
    final windowStart = t.subtract(const Duration(minutes: 1));
    _calls.removeWhere((dt) => dt.isBefore(windowStart));
    return _calls.length >= limitPerMinute;
  }
}

/// 外部查询中间件（实现 [ExternalQueryProvider]）。
///
/// 包裹裸 [ExternalQueryProvider] 上层，为外部查询提供缓存/限流/超时/取消保护。
/// 作为 [ExternalQueryProvider] 注入 AgentHub（经 `externalQueryMiddlewareProvider`），
/// 使两 Skill（WebSearchSkill/WeatherSkill）走 middleware-wrapped provider 统一
/// 进入 live 链路，保护生效（GAP G2 接线）。
///
/// [query] 为 [ExternalQueryProvider] 适配器：委托 [call] 复用全部保护，
/// **不重复实现任何保护逻辑**（纪律 3）；[id]/[name]/[category]/[mode]/
/// [healthCheck] 透传自被包裹 provider。
class ExternalQueryMiddleware implements ExternalQueryProvider {
  final ExternalQueryProvider _provider;

  /// 缓存 TTL（默认 5 分钟）。
  final Duration cacheTtl;

  /// 限流上限（默认 60 次/分钟/服务）。
  final int rateLimitPerMinute;

  /// 请求超时（默认 15 秒）。
  final Duration timeout;

  /// 进程内缓存（key = `'$serviceId:${jsonEncode(params)}'`，Pitfall 4）。
  final Map<String, _CacheEntry> _cache = {};

  /// 按 serviceId 的限流桶。
  final Map<String, _RateBucket> _buckets = {};

  ExternalQueryMiddleware(
    this._provider, {
    this.cacheTtl = const Duration(minutes: 5),
    this.rateLimitPerMinute = 60,
    this.timeout = const Duration(seconds: 15),
  });

  /// 执行外部查询（带缓存/限流/超时/取消保护）。
  ///
  /// [serviceId] 为目标服务 id；[params] 为服务入参；[cancelToken] 可选取消令牌。
  /// 实现顺序：
  /// 1. 缓存命中且未过期 → 直接返回
  /// 2. `cancelToken?.throwIfCanceled()`（取消检查）
  /// 3. 限流检查，超限抛 [RateLimitException]
  /// 4. `await _provider.query(...).timeout(...)`（超时保护）
  /// 5. 写缓存
  Future<ExternalQueryResult> call(
    String serviceId,
    Map<String, dynamic> params, {
    CancellationToken? cancelToken,
  }) async {
    final cacheKey = _cacheKey(serviceId, params);

    // 1. 缓存命中且未过期 → 直接返回
    final cached = _cache[cacheKey];
    if (cached != null) {
      final age = DateTime.now().difference(cached.timestamp);
      if (age < cacheTtl) {
        return cached.result;
      }
      _cache.remove(cacheKey); // 过期清理
    }

    // 2. 取消检查（调用前）
    cancelToken?.throwIfCanceled();

    // 3. 限流检查
    final bucket = _buckets.putIfAbsent(serviceId, _RateBucket.new);
    if (bucket.isLimited(rateLimitPerMinute)) {
      throw RateLimitException(
        '外部查询超限（$rateLimitPerMinute次/分钟）',
        retryAfter: const Duration(seconds: 30),
      );
    }
    bucket.record();

    // 4. 执行查询（带超时保护）
    final result = await _provider.query(serviceId, params).timeout(
          timeout,
          onTimeout: () => throw const NetworkException(
            '外部查询超时',
            code: GrpcErrorCode.requestTimeout,
          ),
        );

    // 5. 写缓存
    _cache[cacheKey] = _CacheEntry(result, DateTime.now());
    return result;
  }

  // ═══ 公开 API — ExternalQueryProvider 适配器 ═══

  /// ExternalQueryProvider 适配器：委托 [call] 复用全部保护
  /// （缓存/限流/超时/取消），不重复实现任何保护逻辑。
  @override
  Future<ExternalQueryResult> query(String serviceId, Map<String, dynamic> params) =>
      call(serviceId, params);

  @override
  String get id => _provider.id;

  @override
  String get name => _provider.name;

  @override
  String get category => _provider.category;

  @override
  ExternalQueryMode get mode => _provider.mode;

  @override
  Future<TestResult> healthCheck() => _provider.healthCheck();

  // ═══ 私有 — 缓存 key 生成 ═══

  /// 规范化缓存 key：params 用 [SplayTreeMap] 按键排序后 [jsonEncode]，
  /// 使逻辑等价但插入序不同的 params 命中同一 key（WR-04）。
  String _cacheKey(String serviceId, Map<String, dynamic> params) =>
      '$serviceId:${jsonEncode(SplayTreeMap<String, dynamic>.from(params))}';
}
