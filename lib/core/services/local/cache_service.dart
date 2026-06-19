import '../../utils/nebula_logger.dart';
import 'hive_service.dart';

/// 业务友好的缓存抽象服务，支持 TTL 过期。
class CacheService {
  static final _log = NebulaLogger('CacheService');
  final HiveService _hiveService;

  CacheService(this._hiveService);

  static const String _cachedAtPrefix = '_cachedAt_';

  /// 并发请求锁：同一 key 的正在进行的 fetch 被复用，避免重复网络请求。
  final Map<String, Future<dynamic>> _inflight = {};

  /// 获取缓存值，若不存在或已过期则通过 fetcher 获取并缓存。
  ///
  /// 并发安全：多个并发调用同一 key 时，只有第一个触发 [fetcher]，
  /// 其余等待并复用结果。
  Future<T> getOrFetch<T>({
    required String boxName,
    required String key,
    required Future<T> Function() fetcher,
    Duration ttl = const Duration(minutes: 5),
  }) async {
    // 检查是否已缓存且在 TTL 内
    final cachedAt = _hiveService.get<int>(boxName, '$_cachedAtPrefix$key');
    if (cachedAt != null) {
      final age = DateTime.now().millisecondsSinceEpoch - cachedAt;
      if (age < ttl.inMilliseconds) {
        final cached = _hiveService.get<T>(boxName, key);
        if (cached != null) {
          _log.debug('Cache hit: $boxName/$key');
          return cached;
        }
      }
    }

    // 并发去重：已有 in-flight 请求则复用
    final cacheKey = '$boxName/$key';
    final existing = _inflight[cacheKey];
    if (existing != null) {
      _log.debug('Cache inflight: $cacheKey, reusing fetch');
      return existing as Future<T>;
    }

    // 缓存未命中或已过期
    _log.debug('Cache miss: $cacheKey, fetching...');
    final future = () async {
      try {
        final value = await fetcher();
        await _hiveService.put(boxName, key, value);
        await _hiveService.put(
          boxName,
          '$_cachedAtPrefix$key',
          DateTime.now().millisecondsSinceEpoch,
        );
        return value;
      } finally {
        _inflight.remove(cacheKey);
      }
    }();
    _inflight[cacheKey] = future;
    return future;
  }

  /// 使指定缓存失效
  Future<void> invalidate(String boxName, String key) async {
    await _hiveService.delete(boxName, key);
    await _hiveService.delete(boxName, '$_cachedAtPrefix$key');
  }

  /// 清空指定 Box 的全部缓存
  Future<void> invalidateAll(String boxName) async {
    await _hiveService.clear(boxName);
  }
}
