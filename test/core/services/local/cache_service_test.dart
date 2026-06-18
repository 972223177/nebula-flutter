import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/local/cache_service.dart';
import 'package:nebula_flutter/core/services/local/hive_service.dart';

/// 模拟 HiveService 用于 CacheService 测试
class MockHiveService extends HiveService {
  final Map<String, Map<String, dynamic>> _store = {};
  bool initCalled = false;

  @override
  Future<void> init() async {
    initCalled = true;
  }

  @override
  T? get<T>(String boxName, String key) {
    return _store[boxName]?[key] as T?;
  }

  @override
  Future<void> put(String boxName, String key, dynamic value) async {
    _store.putIfAbsent(boxName, () => {});
    _store[boxName]![key] = value;
  }

  @override
  Future<void> delete(String boxName, String key) async {
    _store[boxName]?.remove(key);
  }

  @override
  Future<void> clear(String boxName) async {
    _store[boxName]?.clear();
  }
}

void main() {
  late MockHiveService mockHive;
  late CacheService cacheService;

  setUp(() {
    mockHive = MockHiveService();
    cacheService = CacheService(mockHive);
  });

  group('CacheService', () {
    test('getOrFetch 首次调用调用 fetcher', () async {
      final result = await cacheService.getOrFetch<String>(
        boxName: 'test',
        key: 'key1',
        fetcher: () async => 'fetched-value',
      );
      expect(result, equals('fetched-value'));
    });

    test('getOrFetch 再次调用返回缓存值（不调用 fetcher）', () async {
      int fetchCount = 0;

      // 首次调用
      await cacheService.getOrFetch<String>(
        boxName: 'test',
        key: 'key1',
        fetcher: () async {
          fetchCount++;
          return 'cached-value';
        },
      );

      // 第二次调用应使用缓存
      final result = await cacheService.getOrFetch<String>(
        boxName: 'test',
        key: 'key1',
        fetcher: () async {
          fetchCount++;
          return 'new-value';
        },
      );

      expect(result, equals('cached-value'));
      expect(fetchCount, equals(1));
    });

    test('invalidate 删除缓存', () async {
      await cacheService.getOrFetch<String>(
        boxName: 'test',
        key: 'key1',
        fetcher: () async => 'old-value',
      );

      await cacheService.invalidate('test', 'key1');

      final result = await cacheService.getOrFetch<String>(
        boxName: 'test',
        key: 'key1',
        fetcher: () async => 'new-value',
      );
      expect(result, equals('new-value'));
    });

    test('invalidateAll 清空整个 Box', () async {
      await cacheService.getOrFetch<String>(
        boxName: 'test',
        key: 'key1',
        fetcher: () async => 'value1',
      );
      await cacheService.getOrFetch<String>(
        boxName: 'test',
        key: 'key2',
        fetcher: () async => 'value2',
      );

      await cacheService.invalidateAll('test');

      // 验证 fetcher 再次被调用
      final result1 = await cacheService.getOrFetch<String>(
        boxName: 'test',
        key: 'key1',
        fetcher: () async => 'fresh1',
      );
      expect(result1, equals('fresh1'));
    });
  });
}
