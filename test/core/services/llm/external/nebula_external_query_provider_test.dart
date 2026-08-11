/// NebulaExternalQueryProvider 单测（EXTERNAL-03 / D-04 / D-05）。
///
/// 验证：query 走 repo.callService + ExternalQueryResult.fromResultJson、
/// AppException 原样上抛（strict 路径）、healthCheck 经 listServices 探测。
/// 手动 Fake（implements ExternalQueryRepository），禁 mockito。
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/error/app_exceptions.dart'
    show AppException, NetworkException;
import 'package:nebula_flutter/core/services/llm/external/external_query_provider.dart';
import 'package:nebula_flutter/core/services/llm/external/external_query_repository.dart';
import 'package:nebula_flutter/core/services/llm/external/nebula_external_query_provider.dart';
import 'package:nebula_flutter/generated/nebula/external/external_service.pb.dart';

/// 手动 Fake Repository：记录 callService 调用，返回预设 result_json 或抛异常。
class _FakeRepository implements ExternalQueryRepository {
  _FakeRepository({this.results = const {}, this.throwOnCall = false});

  final Map<String, String> results;
  final bool throwOnCall;
  final List<(String, String)> calls = [];
  final List<List<String>?> listServicesIdsCalls = [];
  bool listServicesShouldThrow = false;
  Exception? lastThrown;

  @override
  Future<CallToolResult> callTool(String serviceId, String paramsJson) async {
    calls.add((serviceId, paramsJson));
    if (throwOnCall) {
      lastThrown = const NetworkException('repo error', code: 1000);
      throw lastThrown!;
    }
    return CallToolResult(resultJson: results[serviceId] ?? '{}', isError: false);
  }

  @override
  Future<ListToolsResult> listTools({
    String? category,
    bool onlyAvailable = false,
    List<String>? names,
    String? searchKeyword,
  }) async {
    listServicesIdsCalls.add(names);
    if (listServicesShouldThrow) {
      throw const NetworkException('list failed', code: 1000);
    }
    return ListToolsResult();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('NebulaExternalQueryProvider.query', () {
    test('web_search 调用 repo.callService 并解析 formatted + items', () async {
      final repo = _FakeRepository(results: {
        'web_search': jsonEncode({
          'formatted': '结果文本',
          'items': [
            {'title': 't1', 'snippet': 's1', 'url': 'u1'},
          ],
        }),
      });
      final provider = NebulaExternalQueryProvider(repo);

      final result = await provider.query('web_search', {'query': 'flutter', 'max_results': 5});

      expect(repo.calls, hasLength(1));
      expect(repo.calls.first.$1, 'web_search');
      final params = jsonDecode(repo.calls.first.$2) as Map<String, dynamic>;
      expect(params['query'], 'flutter');
      expect(params['max_results'], 5);
      expect(result.formatted, '结果文本');
      expect(result.items, hasLength(1));
      expect(result.items.first['title'], 't1');
    });

    test('weather 走 callService，解析仅 formatted（items 为空）', () async {
      final repo = _FakeRepository(results: {
        'weather': jsonEncode({'formatted': '北京 晴 25°C'}),
      });
      final provider = NebulaExternalQueryProvider(repo);

      final result = await provider.query('weather', {'city': '北京'});

      expect(repo.calls, hasLength(1));
      expect(repo.calls.first.$1, 'weather');
      final params = jsonDecode(repo.calls.first.$2) as Map<String, dynamic>;
      expect(params['city'], '北京');
      expect(result.formatted, '北京 晴 25°C');
      expect(result.items, isEmpty);
    });

    test('repo 抛 AppException 时 query 原样上抛（strict 路径不 try-catch）', () async {
      final repo = _FakeRepository(throwOnCall: true);
      final provider = NebulaExternalQueryProvider(repo);

      await expectLater(
        provider.query('web_search', {'query': 'x'}),
        throwsA(isA<AppException>()),
      );
    });
  });

  group('NebulaExternalQueryProvider 元数据', () {
    test('id == nebula, mode == ExternalQueryMode.nebula', () {
      final provider = NebulaExternalQueryProvider(_FakeRepository());
      expect(provider.id, 'nebula');
      expect(provider.name, 'Nebula');
      expect(provider.mode, ExternalQueryMode.nebula);
    });
  });

  group('NebulaExternalQueryProvider.healthCheck', () {
    test('listServices 成功返回 TestResult.ok', () async {
      final repo = _FakeRepository();
      final provider = NebulaExternalQueryProvider(repo);

      final result = await provider.healthCheck();

      expect(result.ok, isTrue);
      expect(result.error, isNull);
      // listServices 被调用，且带 web_search/weather ids 探测
      expect(repo.listServicesIdsCalls, isNotEmpty);
      expect(repo.listServicesIdsCalls.last, ['web_search', 'weather']);
    });

    test('listServices 抛 AppException 返回 TestResult.error', () async {
      final repo = _FakeRepository()..listServicesShouldThrow = true;
      final provider = NebulaExternalQueryProvider(repo);

      final result = await provider.healthCheck();

      expect(result.ok, isFalse);
      expect(result.error, isNotNull);
    });
  });
}
