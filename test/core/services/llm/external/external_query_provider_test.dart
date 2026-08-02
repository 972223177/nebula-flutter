/// ExternalQueryProvider 抽象单测（EXTERNAL-01 / D-08）。
///
/// 验证：抽象类可被实现、ExternalQueryMode 含 nebula/customDirect 两值、
/// ExternalQueryResult.fromResultJson 对 web_search/weather 不对称 JSON 的解析、
/// TestResult 构造（镜像 CloudProvider.TestResult）。
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/llm/external/external_query_provider.dart';

/// 手动 Fake：验证抽象可被实现。
class _FakeProvider implements ExternalQueryProvider {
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
    return ExternalQueryResult(formatted: 'result', items: const []);
  }

  @override
  Future<TestResult> healthCheck() async => const TestResult(ok: true, latency: Duration.zero);
}

void main() {
  group('ExternalQueryProvider 抽象', () {
    test('可被实现，Fake 覆盖全部抽象方法', () async {
      final p = _FakeProvider();
      expect(p.id, 'fake');
      expect(p.name, 'Fake');
      expect(p.category, 'external');
      expect(p.mode, ExternalQueryMode.nebula);

      final result = await p.query('web_search', {'query': 'test'});
      expect(result.formatted, 'result');
      expect(result.items, isEmpty);

      final hc = await p.healthCheck();
      expect(hc.ok, isTrue);
      expect(hc.latency, Duration.zero);
      expect(hc.error, isNull);
    });
  });

  group('ExternalQueryMode', () {
    test('含 nebula 与 customDirect 两个值', () {
      expect(ExternalQueryMode.values, hasLength(2));
      expect(ExternalQueryMode.values, contains(ExternalQueryMode.nebula));
      expect(ExternalQueryMode.values, contains(ExternalQueryMode.customDirect));
    });
  });

  group('ExternalQueryResult.fromResultJson', () {
    test('web_search 解析 formatted + items', () {
      const json = '{"formatted":"结果文本","items":[{"title":"t1","snippet":"s1","url":"u1"}]}';
      final r = ExternalQueryResult.fromResultJson('web_search', json);
      expect(r.formatted, '结果文本');
      expect(r.items, hasLength(1));
      expect(r.items.first['title'], 't1');
      expect(r.items.first['snippet'], 's1');
      expect(r.items.first['url'], 'u1');
    });

    test('weather 解析仅 formatted，items 为空', () {
      const json = '{"formatted":"北京 晴 25°C"}';
      final r = ExternalQueryResult.fromResultJson('weather', json);
      expect(r.formatted, '北京 晴 25°C');
      expect(r.items, isEmpty);
    });

    test('items 非 List 时容忍，返回空列表不抛错', () {
      const json = '{"formatted":"结果","items":"not-a-list"}';
      final r = ExternalQueryResult.fromResultJson('web_search', json);
      expect(r.formatted, '结果');
      expect(r.items, isEmpty);
    });

    test('formatted 缺失时回退空串', () {
      const json = '{"items":[]}';
      final r = ExternalQueryResult.fromResultJson('web_search', json);
      expect(r.formatted, '');
      expect(r.items, isEmpty);
    });
  });

  group('TestResult', () {
    test('构造携带 ok/latency/error', () {
      const ok = TestResult(ok: true, latency: Duration(milliseconds: 100));
      expect(ok.ok, isTrue);
      expect(ok.latency, const Duration(milliseconds: 100));
      expect(ok.error, isNull);

      const err = TestResult(ok: false, latency: Duration.zero, error: 'boom');
      expect(err.ok, isFalse);
      expect(err.error, 'boom');
    });
  });
}
