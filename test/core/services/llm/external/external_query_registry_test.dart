/// ExternalQueryProviderRegistry + ExternalQueryRouter 单测（EXTERNAL-07 / D-08）。
///
/// 验证：registerDefault 幂等且仅注册 nebula、get/list/contains、
/// router 按 category/serviceId 路由。手动 Fake Provider，禁 mockito。
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/llm/external/external_query_registry.dart';
import 'package:nebula_flutter/core/services/llm/external/external_query_repository.dart';
import 'package:nebula_flutter/core/services/llm/external/external_query_router.dart';
import 'package:nebula_flutter/core/services/llm/external/nebula_external_query_provider.dart';
import 'package:nebula_flutter/generated/nebula/external/external_service.pb.dart';

/// 手动 Fake Repository（implements ExternalQueryRepository，noSuchMethod 兜底）。
class _FakeRepository implements ExternalQueryRepository {
  @override
  Future<CallToolResult> callTool(String serviceId, String paramsJson) async {
    return CallToolResult(resultJson: '{}', isError: false);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('ExternalQueryProviderRegistry', () {
    test('registerDefault 幂等注册，仅含 nebula', () {
      final registry = ExternalQueryProviderRegistry();
      final nebula = NebulaExternalQueryProvider(_FakeRepository());

      registry.registerDefault(nebula);
      final providers = registry.list();

      expect(providers, hasLength(1));
      expect(providers.single.id, 'nebula');
    });

    test('多次 registerDefault 不重复注册', () {
      final registry = ExternalQueryProviderRegistry();
      final nebula = NebulaExternalQueryProvider(_FakeRepository());

      registry.registerDefault(nebula);
      registry.registerDefault(nebula);
      registry.registerDefault(nebula);

      expect(registry.list(), hasLength(1));
    });

    test('get/list/contains 行为正确', () {
      final registry = ExternalQueryProviderRegistry();
      final nebula = NebulaExternalQueryProvider(_FakeRepository());

      registry.registerDefault(nebula);

      expect(registry.get('nebula'), isNotNull);
      expect(registry.get('nonexistent'), isNull);
      expect(registry.list(), hasLength(1));
      expect(registry.list().single.id, 'nebula');
      expect(registry.contains('nebula'), isTrue);
    });

    test('custom Provider 不注册（D-08 隐私模式）', () {
      final registry = ExternalQueryProviderRegistry();
      final nebula = NebulaExternalQueryProvider(_FakeRepository());

      registry.registerDefault(nebula);
      // 无 custom 集合 - 默认仅 nebula
      expect(registry.list(), hasLength(1));
      expect(registry.contains('customDirect'), isFalse);
    });
  });

  group('ExternalQueryRouter', () {
    test('providerFor web_search 返回 nebula Provider', () {
      final registry = ExternalQueryProviderRegistry();
      final nebula = NebulaExternalQueryProvider(_FakeRepository());
      registry.registerDefault(nebula);

      final router = ExternalQueryRouter(registry);
      final provider = router.providerFor('web_search');

      expect(provider, isNotNull);
      expect(provider!.id, 'nebula');
    });

    test('providerFor 带 category 过滤正确', () {
      final registry = ExternalQueryProviderRegistry();
      final nebula = NebulaExternalQueryProvider(_FakeRepository());
      registry.registerDefault(nebula);

      final router = ExternalQueryRouter(registry);
      final match = router.providerFor('web_search', category: 'external');
      expect(match, isNotNull);
      expect(match!.id, 'nebula');

      final noMatch = router.providerFor('web_search', category: 'nonexistent');
      expect(noMatch, isNull);
    });

    test('providerFor 空注册表返回 null', () {
      final registry = ExternalQueryProviderRegistry();
      final router = ExternalQueryRouter(registry);

      expect(router.providerFor('web_search'), isNull);
    });
  });
}
