// NebulaServiceRegistry 单测（Phase 10，FC-02）。
//
// 覆盖：refresh 拉取、TTL 缓存、versionHash 失效、getService/list、strict 透传。
//
// 命令铁律：本项目统一用 `flutter test`（禁止 `dart test`）。
library;

import 'package:fixnum/fixnum.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/error/app_exceptions.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec.dart';
import 'package:nebula_flutter/core/services/llm/external/external_query_repository.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/nebula_service_registry.dart';
import 'package:nebula_flutter/generated/nebula/external/external_service.pb.dart';

/// Fake ExternalQueryRepository：override listServices 返回可控结果。
class _FakeExternalQueryRepository extends ExternalQueryRepository {
  _FakeExternalQueryRepository() : super(_NoopCodec());

  List<ServiceDescriptor> descriptors = [];
  String versionHash = 'v1';
  AppException? throwError;
  int listServicesCallCount = 0;

  @override
  Future<ListServicesResponse> listServices({
    String? category,
    bool onlyAvailable = false,
    List<String>? ids,
    String? searchKeyword,
  }) async {
    listServicesCallCount++;
    final err = throwError;
    if (err != null) throw err;
    return ListServicesResponse(
      services: descriptors,
      cacheTtlSeconds: Int64(300),
      versionHash: versionHash,
    );
  }
}

class _NoopCodec implements GrpcCodec {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

ServiceDescriptor _svc(String id, {String name = '服务', String desc = '描述'}) =>
    ServiceDescriptor(
      id: id,
      name: name,
      description: desc,
      category: 'search',
      inputSchemaJson: '{"type":"object"}',
      outputSchemaJson: '{"type":"object"}',
      riskLevel: RiskLevel.LOW,
      version: '1.0.0',
      requiresUserConsent: false,
    );

void main() {
  group('NebulaServiceRegistry', () {
    test('refresh 拉取服务并缓存（FC-02）', () async {
      final repo = _FakeExternalQueryRepository()
        ..descriptors = [_svc('web_search'), _svc('weather')];
      final registry = NebulaServiceRegistry(repo);

      final services = await registry.refresh();

      expect(services, hasLength(2));
      expect(registry.hasCached, isTrue);
      expect(services.first.id, 'svc_web_search');
    });

    test('TTL 内返回缓存，不重复 listServices（FC-02）', () async {
      final repo = _FakeExternalQueryRepository()..descriptors = [_svc('web_search')];
      final registry = NebulaServiceRegistry(repo);

      await registry.getServices(); // 首次拉取
      await registry.getServices(); // TTL 内 → 命中缓存

      expect(repo.listServicesCallCount, 1, reason: 'TTL 内不应重复拉取');
    });

    test('超过 TTL 触发重拉（FC-02）', () async {
      final repo = _FakeExternalQueryRepository()..descriptors = [_svc('web_search')];
      // TTL = 0 → 每次都过期
      final registry = NebulaServiceRegistry(repo, ttl: Duration.zero);

      await registry.getServices();
      await registry.getServices();

      expect(repo.listServicesCallCount, 2, reason: 'TTL 过期应重拉');
    });

    test('versionHash 变化强制刷新（FC-02）', () async {
      final repo = _FakeExternalQueryRepository()..descriptors = [_svc('web_search')];
      final registry = NebulaServiceRegistry(repo);

      await registry.getServices();
      // 后端新增服务，versionHash 变化
      repo.descriptors = [_svc('web_search'), _svc('weather')];
      repo.versionHash = 'v2';

      await registry.getServicesWithVersionCheck();
      final services = await registry.getServices();

      expect(services, hasLength(2), reason: 'versionHash 变化应刷新缓存看到新服务');
    });

    test('versionHash 未变且 TTL 内返回旧缓存（FC-02）', () async {
      final repo = _FakeExternalQueryRepository()..descriptors = [_svc('web_search')];
      final registry = NebulaServiceRegistry(repo);

      await registry.getServices();
      await registry.getServicesWithVersionCheck();

      expect(repo.listServicesCallCount, 2,
          reason: 'version check 需一次 listServices 比对 hash，但服务不变不刷新');
    });

    test('getService 按 svc_ 前缀命中，未找到返回 null（FC-02）', () async {
      final repo = _FakeExternalQueryRepository()..descriptors = [_svc('web_search')];
      final registry = NebulaServiceRegistry(repo);

      final found = await registry.getService('svc_web_search');
      final missing = await registry.getService('svc_nonexistent');

      expect(found, isNotNull);
      expect(found!.serviceId, 'web_search');
      expect(missing, isNull);
    });

    test('list 返回不可变快照（FC-02）', () async {
      final repo = _FakeExternalQueryRepository()..descriptors = [_svc('web_search')];
      final registry = NebulaServiceRegistry(repo);

      final services = await registry.list();
      expect(services, hasLength(1));
      expect(() => services.add(services.first), throwsUnsupportedError);
    });

    test('strict：listServices 抛 AppException 时上抛（FC-02）', () async {
      final repo = _FakeExternalQueryRepository()
        ..throwError = const NetworkException('服务不可用', code: 1601);
      final registry = NebulaServiceRegistry(repo);

      await expectLater(
        registry.getServices(),
        throwsA(isA<AppException>()),
      );
    });
  });
}
