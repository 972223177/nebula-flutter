/// ExternalQueryMiddleware：缓存 + 限流 + 超时 + 取消（EXTERNAL-06）。
///
/// 包裹 [ExternalQueryProvider] 上层，为外部查询提供：
/// - **缓存**：相同 serviceId+params 命中进程内缓存（TTL 5min，key 含 serviceId+params）
/// - **限流**：60 次/分钟/服务（超限抛 [RateLimitException]）
/// - **超时**：15s 未完成抛 [NetworkException]（code = requestTimeout）
/// - **取消**：调用前检查 [CancellationToken.throwIfCanceled]
///
/// 复用既有异常原语（[RateLimitException] / [NetworkException]），**不新建异常类型**。
///
/// 安全 / 正确性硬化（code-review WR-02 / WR-06 / IN-01 / IN-02 / IN-04）：
/// - WR-02：缓存与限流 key 均带 `identity`（用户身份）前缀，隔离跨用户缓存投毒（T-09-02）。
/// - IN-04：缓存 key 对嵌套 map 递归按键排序后编码，插入序不敏感。
/// - IN-02 + IN-05：缓存 / 限流桶有容量上限，防无限增长（超限驱逐最旧）。
/// - IN-01：限流 `retryAfter` 与实际窗口（60s）一致。
/// - WR-06：超时 / 失败的查询不消耗成功配额。注（IN-07）：超时后底层查询**不会**被真正
///   取消，而是悬空直至自然完成、其结果被 `.timeout` 丢弃（[ExternalQueryProvider] 无取消
///   能力）；配额/缓存语义不受影响。
library;

import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:nebula_flutter/core/error/app_exceptions.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_error_code.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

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
  /// 窗口内调用时间戳。
  final List<DateTime> _calls = [];

  /// 最近一次调用时间（用于容量驱逐时找最旧桶；无调用记录为 null）。
  DateTime? get lastCallTime => _calls.isEmpty ? null : _calls.last;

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

  /// 缓存 / 限流桶最大容量（IN-02 + IN-05，防无限增长）。
  final int maxEntries;

  /// 用户身份（WR-02，跨用户隔离）。为空则不隔离（单用户/未登录兜底）。
  final String identity;

  /// 进程内缓存（key = `'$identity:$serviceId:${_normalizedParams(params)}'`）。
  final Map<String, _CacheEntry> _cache = {};

  /// 按 serviceId（含 identity 前缀）的限流桶。
  final Map<String, _RateBucket> _buckets = {};

  ExternalQueryMiddleware(
    this._provider, {
    this.cacheTtl = const Duration(minutes: 5),
    this.rateLimitPerMinute = 60,
    this.timeout = const Duration(seconds: 15),
    this.maxEntries = 128,
    this.identity = '',
  });

  /// 执行外部查询（带缓存/限流/超时/取消保护）。
  ///
  /// [serviceId] 为目标服务 id；[params] 为服务入参；[cancelToken] 可选取消令牌。
  /// 实现顺序：
  /// 1. 缓存命中且未过期 → 直接返回
  /// 2. `cancelToken?.throwIfCanceled()`（取消检查）
  /// 3. 限流检查，超限抛 [RateLimitException]（成功配额语义 WR-06）
  /// 4. `await _provider.query(...).timeout(...)`（超时保护，WR-06 尽力取消）
  /// 5. 成功才记录配额 + 写缓存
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

    // 3. 限流检查（按 identity+serviceId 隔离桶）
    final bucketKey = _bucketKey(serviceId);
    final bucket = _buckets.putIfAbsent(bucketKey, _RateBucket.new);
    _enforceBucketCap();
    if (bucket.isLimited(rateLimitPerMinute)) {
      // IN-01：retryAfter 与实际滑动窗口一致（60s）。
      throw RateLimitException(
        '外部查询超限（$rateLimitPerMinute次/分钟）',
        retryAfter: const Duration(seconds: 60),
      );
    }

    // 4. 执行查询（带超时保护；WR-06 超时不消耗配额、不写缓存。
    //    IN-07：超时后底层查询不真正取消，其结果被 .timeout 丢弃直至自然完成。）
    final ExternalQueryResult result;
    try {
      result = await _provider.query(serviceId, params).timeout(
            timeout,
            onTimeout: () => throw const NetworkException(
              '外部查询超时',
              code: GrpcErrorCode.requestTimeout,
            ),
          );
    } on NetworkException {
      // WR-06：超时（NetworkException requestTimeout）不消耗配额、不写缓存。
      rethrow;
    } on TimeoutException {
      // 兜底：其余超时形态同样不消耗配额、不写缓存。
      throw const NetworkException(
        '外部查询超时',
        code: GrpcErrorCode.requestTimeout,
      );
    }

    // 5. 成功才记录配额 + 写缓存（WR-06：失败/超时不消耗成功配额）
    bucket.record();
    _cache[cacheKey] = _CacheEntry(result, DateTime.now());
    _enforceCacheCap();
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

  // ═══ 私有 — 缓存 key / 容量 / 桶 key ═══

  /// 规范化缓存 key：params 递归按键排序后编码（WR-04 + IN-04），
  /// 使逻辑等价但插入序不同的 params 命中同一 key；带 identity 前缀（WR-02）。
  String _cacheKey(String serviceId, Map<String, dynamic> params) =>
      '$identity:$serviceId:${jsonEncode(_normalize(params))}';

  /// 限流桶 key（WR-02：按 identity+serviceId 隔离）。
  String _bucketKey(String serviceId) => '$identity:$serviceId';

  /// 测试钩子（IN-06）：暴露 [identity] 参与缓存 key 构造的事实，供单测断言
  /// 「identity 变化 ⇒ key 变化」，证明跨用户隔离来自 identity 而非实例隔离。
  @visibleForTesting
  String debugCacheKey(String serviceId, Map<String, dynamic> params) =>
      _cacheKey(serviceId, params);

  @visibleForTesting
  String debugBucketKey(String serviceId) => _bucketKey(serviceId);

  /// 递归规范化：map 按键排序、嵌套 map/list 递归处理，list 保持有序。
  static Object? _normalize(Object? value) {
    if (value is Map) {
      final sorted = SplayTreeMap<String, Object?>();
      value.forEach((k, v) => sorted[k.toString()] = _normalize(v));
      return sorted;
    }
    if (value is List) {
      return value.map(_normalize).toList();
    }
    return value;
  }

  /// 缓存容量上限（IN-02）：超限驱逐最旧条目，防无限增长。
  void _enforceCacheCap() {
    if (_cache.length <= maxEntries) return;
    final oldest = _cache.entries
        .reduce((a, b) => a.value.timestamp.isBefore(b.value.timestamp) ? a : b);
    _cache.remove(oldest.key);
  }

  /// 限流桶容量上限（IN-05）：超限驱逐最旧桶，防多 identity/多服务下无限增长。
  void _enforceBucketCap() {
    if (_buckets.length <= maxEntries) return;
    // 按桶内最近一次调用时间找最旧桶驱逐（无记录的桶视为最旧）。
    DateTime? oldestTime;
    String? oldestKey;
    for (final e in _buckets.entries) {
      final last = e.value.lastCallTime;
      if (last == null) {
        oldestKey = e.key;
        oldestTime = null;
        break;
      }
      if (oldestTime == null || last.isBefore(oldestTime)) {
        oldestTime = last;
        oldestKey = e.key;
      }
    }
    if (oldestKey != null) _buckets.remove(oldestKey);
  }
}
