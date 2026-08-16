// ExternalToolsRefreshStep 单测（外部服务工具列表补偿刷新）。
//
// 覆盖：断连补偿时「hash 比对」——server hash 与缓存 hash 一致则不拉取
// （补偿阶段少一次 gRPC）、无缓存时首拉；拉取失败被补偿框架记录不中断。
//
// 命令铁律：本项目统一用 `flutter test`（禁止 `dart test`）。
library;

import 'package:fixnum/fixnum.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/error/app_exceptions.dart';
import 'package:nebula_flutter/core/services/grpc/compensation/compensation_step.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_isolate_event.dart';
import 'package:nebula_flutter/core/services/llm/external/external_query_providers.dart';
import 'package:nebula_flutter/core/services/llm/external/external_query_repository.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/external_tools_compensation_step.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/function_calling_providers.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/nebula_service_registry.dart';
import 'package:nebula_flutter/core/utils/providers.dart';
import 'package:nebula_flutter/generated/nebula/external/external_service.pb.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NoopCodec implements GrpcCodec {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeExternalQueryRepository extends ExternalQueryRepository {
  _FakeExternalQueryRepository() : super(_NoopCodec());

  List<Tool> tools = [];
  String versionHash = 'v1';
  NetworkException? throwError;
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

Tool _svc(String id) => Tool(
  name: id,
  title: '服务-$id',
  description: '描述',
  category: 'search',
  inputSchema: '{"type":"object"}',
  outputSchema: '{"type":"object"}',
  riskLevel: RiskLevel.LOW,
  version: '1.0.0',
  requiresUserConsent: false,
);

ProviderContainer _container(
  SharedPreferences prefs,
  _FakeExternalQueryRepository repo,
  NebulaServiceRegistry registry,
) {
  return ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      externalQueryRepositoryProvider.overrideWithValue(repo),
      nebulaServiceRegistryProvider.overrideWithValue(registry),
    ],
  );
}

CompensationContext _ctx(ProviderContainer container) => CompensationContext(
  container: container,
  event: ReconnectSuccessEvent(reconnectedAt: DateTime.now()),
  startedAt: DateTime.now(),
);

void main() {
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  test('server hash 与缓存 hash 一致 -> 补偿不拉取（补偿阶段少一次 gRPC）', () async {
    final repo = _FakeExternalQueryRepository()..tools = [_svc('web_search')];
    final registry = NebulaServiceRegistry(repo);
    await registry.refresh(); // 缓存 hash='v1'
    registry.setServerVersionHash('v1'); // 登录下发 hash 与缓存一致
    final container = _container(prefs, repo, registry);
    addTearDown(container.dispose);
    final before = repo.listToolsCallCount; // 1（refresh）

    await const ExternalToolsRefreshStep().execute(_ctx(container));

    expect(repo.listToolsCallCount, before, reason: 'hash 一致不应拉取');
    final services = await registry.list();
    expect(services, hasLength(1));
    expect(repo.listToolsCallCount, before, reason: '推理命中缓存，不再拉取');
  });

  test('无缓存 -> 补偿首拉一次并持久化', () async {
    final repo = _FakeExternalQueryRepository()..tools = [_svc('web_search')];
    final registry = NebulaServiceRegistry(repo); // 未 refresh，无缓存
    registry.setServerVersionHash('v1');
    final container = _container(prefs, repo, registry);
    addTearDown(container.dispose);

    await const ExternalToolsRefreshStep().execute(_ctx(container));

    expect(repo.listToolsCallCount, 1, reason: '无缓存应拉取一次');
    final services = await registry.list();
    expect(services, hasLength(1));
    expect(repo.listToolsCallCount, 1, reason: '推理命中缓存，不再拉取');
  });

  test('拉取失败 -> execute 抛出（由补偿框架 catch 记入 ctx.errors，不中断）', () async {
    final repo = _FakeExternalQueryRepository()
      ..throwError = const NetworkException('服务不可用', code: 1601);
    final registry = NebulaServiceRegistry(repo);
    registry.setServerVersionHash('v1');
    final container = _container(prefs, repo, registry);
    addTearDown(container.dispose);

    final ctx = _ctx(container);
    // step 与其余补偿步骤一致：不 catch，异常上抛由补偿框架统一 catch
    // 记入 ctx.errors，不中断后续步骤（reconnect_compensation_service_test
    // 已覆盖框架 catch 行为）。
    await expectLater(
      const ExternalToolsRefreshStep().execute(ctx),
      throwsA(isA<NetworkException>()),
    );
  });
}
