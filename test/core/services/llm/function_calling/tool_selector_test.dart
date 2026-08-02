// KeywordToolSelector 单测（Phase 10，FC-01/FC-02）。
//
// 覆盖：按 name/description 关键字匹配、top-K 截断、大小写不敏感、无匹配返回空。
//
// 命令铁律：本项目统一用 `flutter test`（禁止 `dart test`）。
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/grpc/grpc_codec.dart';
import 'package:nebula_flutter/core/services/llm/core/skill.dart' show SkillRiskLevel;
import 'package:nebula_flutter/core/services/llm/external/external_query_repository.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/nebula_service.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/tool_selector.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';

NebulaService _svc({
  required String serviceId,
  required String name,
  required String description,
}) => NebulaService(
  repo: _FakeExternalQueryRepository(),
  serviceId: serviceId,
  name: name,
  version: '1.0.0',
  description: description,
  category: 'search',
  requiresUserConsent: false,
  riskLevel: SkillRiskLevel.low,
  inputSchema: const SchemaObject(properties: {}),
  outputSchema: const SchemaObject(properties: {}),
);

class _FakeExternalQueryRepository extends ExternalQueryRepository {
  _FakeExternalQueryRepository() : super(_NoopCodec());
}

class _NoopCodec implements GrpcCodec {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  const selector = KeywordToolSelector();

  group('KeywordToolSelector.select', () {
    final services = [
      _svc(serviceId: 'web_search', name: '网页搜索', description: '搜索互联网信息'),
      _svc(serviceId: 'weather', name: '天气查询', description: '查询城市天气'),
      _svc(serviceId: 'geo_ip', name: 'IP 定位', description: '查询 IP 归属地'),
    ];

    test('按意图关键字匹配返回服务（FC-01）', () {
      final result = selector.select(services, '帮我查一下今天天气');

      expect(result, isNotEmpty);
      expect(result.first.serviceId, 'weather', reason: '天气意图应命中天气服务');
    });

    test('大小写不敏感（FC-01）', () {
      final englishServices = [
        _svc(serviceId: 'web_search', name: 'Web Search', description: 'Search the internet'),
        _svc(serviceId: 'weather', name: 'Weather', description: 'Get city weather'),
      ];
      final result = selector.select(englishServices, 'SEARCH WEB');

      expect(result, isNotEmpty);
      expect(result.first.serviceId, 'web_search', reason: '大小写不敏感匹配');
    });

    test('top-K 截断（FC-01）', () {
      // 一个意图命中多个服务时只取 top-2
      final broad = selector.select(services, '查询', topK: 2);
      expect(broad.length, lessThanOrEqualTo(2));
    });

    test('无匹配返回空列表不抛（FC-01）', () {
      final result = selector.select(services, 'nothing related');
      expect(result, isEmpty);
    });

    test('空意图或空列表返回空（FC-01）', () {
      expect(selector.select(services, '   '), isEmpty);
      expect(selector.select(const [], '天气'), isEmpty);
    });
  });
}
