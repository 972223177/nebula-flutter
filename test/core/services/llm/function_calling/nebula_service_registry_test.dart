// NebulaServiceRegistry 单测（Phase 10，FC-02 + 工具列表缓存改造）。
//
// 覆盖：refresh 拉取、登录 hash 驱动缓存（匹配→不再拉取 / 变化→主动刷新）、
// 未设置 hash 时 TTL 兜底、刷新失败降级旧缓存、getService/list、strict 透传。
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

/// Fake ExternalQueryRepository：override listTools 返回可控结果。
class _FakeExternalQueryRepository extends ExternalQueryRepository {
  _FakeExternalQueryRepository() : super(_NoopCodec());

  List<Tool> tools = [];
  String versionHash = 'v1';
  AppException? throwError;
  int listToolsCallCount = 0;

  @override
  Future<ListToolsResult> listTools({
    String? category,
    bool onlyAvailable = false,
    List<String>? names,
    String? searchKeyword,
  }) async {
    listToolsCallCount++;
    final err = throwError;
    if (err != null) throw err;
    return ListToolsResult(
      tools: tools,
      cacheTtlSeconds: Int64(300),
      versionHash: versionHash,
    );
  }
}

class _NoopCodec implements GrpcCodec {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Tool _svc(String id, {String name = '服务', String desc = '描述'}) =>
    Tool(
      name: id,
      title: name,
      description: desc,
      category: 'search',
      inputSchema: '{"type":"object"}',
      outputSchema: '{"type":"object"}',
      riskLevel: RiskLevel.LOW,
      version: '1.0.0',
      requiresUserConsent: false,
    );

void main() {
  group('NebulaServiceRegistry', () {
    test('refresh 拉取服务并缓存（FC-02）', () async {
      final repo = _FakeExternalQueryRepository()
        ..tools = [_svc('web_search'), _svc('weather')];
      final registry = NebulaServiceRegistry(repo);

      final services = await registry.refresh();

      expect(services, hasLength(2));
      expect(registry.hasCached, isTrue);
      expect(services.first.id, 'svc_web_search');
    });

    test('setServerVersionHash 匹配 -> 推理不再调用 listTools（缓存改造核心）', () async {
      final repo = _FakeExternalQueryRepository()..tools = [_svc('web_search')];
      final registry = NebulaServiceRegistry(repo);

      // 首启拉取一次（无缓存）
      await registry.getServices();
      expect(repo.listToolsCallCount, 1, reason: '首启应拉取一次');

      // 登录下发 hash 与缓存 hash 一致 -> 后续 getServices 不再调 listTools
      registry.setServerVersionHash('v1');
      await registry.getServices();
      await registry.getServices();
      await registry.getServices();

      expect(repo.listToolsCallCount, 1,
          reason: 'hash 匹配时推理前不应再调用 tools/list');
    });

    test('setServerVersionHash 变化 -> 主动刷新一次（服务端发版后重登）', () async {
      final repo = _FakeExternalQueryRepository()..tools = [_svc('web_search')];
      final registry = NebulaServiceRegistry(repo);

      await registry.getServices();
      registry.setServerVersionHash('v1');
      expect(repo.listToolsCallCount, 1);

      // 服务端发版：工具清单 + hash 变化
      repo.tools = [_svc('web_search'), _svc('weather')];
      repo.versionHash = 'v2';
      // 重新登录下发新 hash -> registry 主动刷新
      await registry.setServerVersionHash('v2');

      expect(repo.listToolsCallCount, 2, reason: 'hash 变化应主动刷新');
      final services = await registry.getServices();
      expect(services, hasLength(2), reason: '刷新后应看到新服务');
    });

    test('setServerVersionHash 相同 -> 不刷新（保持缓存）', () async {
      final repo = _FakeExternalQueryRepository()..tools = [_svc('web_search')];
      final registry = NebulaServiceRegistry(repo);

      await registry.getServices();
      await registry.setServerVersionHash('v1'); // 主动刷新（已缓存+第一次设 hash）
      final callCountAfterFirst = repo.listToolsCallCount;
      await registry.setServerVersionHash('v1'); // 相同 hash -> 不刷新

      expect(repo.listToolsCallCount, callCountAfterFirst, reason: '相同 hash 不应刷新');
    });

    test('未设置 server hash -> 退化为 TTL 缓存（向后兼容）', () async {
      final repo = _FakeExternalQueryRepository()..tools = [_svc('web_search')];
      final registry = NebulaServiceRegistry(repo);

      await registry.getServices(); // 首次拉取
      await registry.getServices(); // TTL 内 -> 命中缓存

      expect(repo.listToolsCallCount, 1, reason: 'TTL 内不应重复拉取');
    });

    test('未设置 server hash 且 TTL 过期 -> 重拉', () async {
      final repo = _FakeExternalQueryRepository()..tools = [_svc('web_search')];
      // TTL = 0 -> 每次都过期
      final registry = NebulaServiceRegistry(repo, ttl: Duration.zero);

      await registry.getServices();
      await registry.getServices();

      expect(repo.listToolsCallCount, 2, reason: 'TTL 过期应重拉');
    });

    test('刷新失败但有旧缓存 -> 降级返回旧缓存（故障兜底）', () async {
      final repo = _FakeExternalQueryRepository()..tools = [_svc('web_search')];
      final registry = NebulaServiceRegistry(repo);

      await registry.getServices();
      registry.setServerVersionHash('v1');

      // 服务端发版，但 listTools 此时失败
      repo.versionHash = 'v2';
      repo.throwError = const NetworkException('服务不可用', code: 1601);

      final services = await registry.getServices();

      expect(services, hasLength(1),
          reason: '刷新失败但有旧缓存应继续用旧缓存，不阻塞推理');
    });

    test('无缓存且 listTools 抛 AppException -> strict 上抛', () async {
      final repo = _FakeExternalQueryRepository()
        ..throwError = const NetworkException('服务不可用', code: 1601);
      final registry = NebulaServiceRegistry(repo);

      await expectLater(
        registry.getServices(),
        throwsA(isA<AppException>()),
      );
    });

    test('getService 按 svc_ 前缀命中，未找到返回 null（FC-02）', () async {
      final repo = _FakeExternalQueryRepository()..tools = [_svc('web_search')];
      final registry = NebulaServiceRegistry(repo);

      final found = await registry.getService('svc_web_search');
      final missing = await registry.getService('svc_nonexistent');

      expect(found, isNotNull);
      expect(found!.serviceId, 'web_search');
      expect(missing, isNull);
    });

    test('list 返回不可变快照（FC-02）', () async {
      final repo = _FakeExternalQueryRepository()..tools = [_svc('web_search')];
      final registry = NebulaServiceRegistry(repo);

      final services = await registry.list();
      expect(services, hasLength(1));
      expect(() => services.add(services.first), throwsUnsupportedError);
    });

    test('从持久化恢复缓存 -> 首次推理不再调用 listTools（重启后零拉取）', () async {
      final repo = _FakeExternalQueryRepository()..tools = [_svc('web_search')];
      // 模拟上次会话持久化的 ListToolsResult
      final restored = ListToolsResult(
        tools: [_svc('web_search')],
        cacheTtlSeconds: Int64(300),
        versionHash: 'v1',
      );

      final registry = NebulaServiceRegistry(repo)
        ..restoreFromToolsResult(restored)
        ..setServerVersionHash('v1');

      // 恢复后 serverHash 与缓存 hash 匹配 -> 首次 getServices 直接命中缓存
      final services = await registry.getServices();

      expect(repo.listToolsCallCount, 0, reason: '重启后首次推理不应调用 tools/list');
      expect(services, hasLength(1));
    });

    test('恢复的 hash 与服务端不符 -> 主动刷新', () async {
      final repo = _FakeExternalQueryRepository()..tools = [_svc('web_search')];
      final restored = ListToolsResult(
        tools: [_svc('web_search')],
        cacheTtlSeconds: Int64(300),
        versionHash: 'old-v1',
      );
      final registry = NebulaServiceRegistry(repo)
        ..restoreFromToolsResult(restored);

      // 服务端发版，登录下发新 hash
      repo.versionHash = 'v2';
      await registry.setServerVersionHash('v2');

      expect(repo.listToolsCallCount, 1, reason: '恢复 hash 与 server 不符应刷新一次');
    });

    test('refresh 成功后触发 onToolsRefreshed 持久化回调', () async {
      final repo = _FakeExternalQueryRepository()..tools = [_svc('web_search')];
      final registry = NebulaServiceRegistry(repo);
      ListToolsResult? persisted;
      registry.onToolsRefreshed = (result) => persisted = result;

      await registry.refresh();

      expect(persisted, isNotNull);
      expect(persisted!.tools, hasLength(1));
      expect(persisted!.versionHash, 'v1');
    });

    test('恢复的 tools 为空 -> 忽略，保持无缓存态（首拉填充）', () async {
      final repo = _FakeExternalQueryRepository()..tools = [_svc('web_search')];
      final empty = ListToolsResult(
        tools: const [],
        cacheTtlSeconds: Int64(300),
        versionHash: 'v1',
      );
      final registry = NebulaServiceRegistry(repo)
        ..restoreFromToolsResult(empty);

      expect(registry.hasCached, isFalse);
      final services = await registry.getServices();
      expect(services, hasLength(1));
      expect(repo.listToolsCallCount, 1, reason: '空缓存应首次拉取');
    });
  });
}
