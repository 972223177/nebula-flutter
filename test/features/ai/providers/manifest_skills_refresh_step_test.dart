// ManifestSkillsRefreshStep 单测（Skill Manifest 补偿刷新）。
//
// 覆盖：断连补偿时「hash 比对」——server hash 与缓存 hash 一致则不拉取
// （补偿阶段少一次 gRPC）、无缓存时首拉；拉取失败被补偿框架记录不中断。
//
// 命令铁律：本项目统一用 `flutter test`（禁止 `dart test`）。
library;

import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/error/app_exceptions.dart';
import 'package:nebula_flutter/core/services/grpc/compensation/compensation_step.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_isolate_event.dart';
import 'package:nebula_flutter/core/services/llm/external/external_query_providers.dart';
import 'package:nebula_flutter/core/services/llm/external/external_query_repository.dart';
import 'package:nebula_flutter/core/services/llm/manifest/manifest_skill_registry.dart';
import 'package:nebula_flutter/core/services/llm/manifest/manifest_security.dart';
import 'package:nebula_flutter/core/services/llm/core/skill_registry.dart';
import 'package:nebula_flutter/core/utils/providers.dart';
import 'package:nebula_flutter/features/ai/providers/manifest_skill_providers.dart'
    show manifestSkillRegistryProvider;
import 'package:nebula_flutter/features/ai/providers/manifest_skills_refresh_step.dart';
import 'package:nebula_flutter/generated/nebula/external/skill_manifest.pb.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NoopCodec implements GrpcCodec {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// 与内置公钥配对的测试私钥（见 manifest_security_test）。
const String _testPrivateKeyB64 =
    'MC4CAQAwBQYDK2VwBCIEIFNbvQse6w8W7Quke40RQAIA3AD0z+ZexApSgfey1XOq';

class _FakeExternalQueryRepository extends ExternalQueryRepository {
  _FakeExternalQueryRepository() : super(_NoopCodec());

  List<SkillManifestEntry> manifests = [];
  String versionHash = 'v1';
  NetworkException? throwError;
  int listSkillsCallCount = 0;

  @override
  Future<ListSkillManifestsResult> listSkills({List<String>? ids}) async {
    listSkillsCallCount++;
    final err = throwError;
    if (err != null) throw err;
    return ListSkillManifestsResult(
      manifests: manifests,
      skillsVersionHash: versionHash,
    );
  }
}

/// 生成一个合法签名的 polish manifest entry（manifestJson + 配套签名）。
Future<SkillManifestEntry> _signedEntry({
  String id = 'polish',
  String version = '1.2.0',
}) async {
  final manifestJson = const JsonEncoder().convert({
    'id': id,
    'version': version,
    'description': '优化输入',
    'riskLevel': 'low',
    'executionMode': 'singleLlmWithFilter',
    'isStreaming': false,
    'inputSchema': {
      'type': 'object',
      'properties': {
        'text': {'type': 'string'},
      },
      'required': ['text'],
    },
    'outputSchema': {
      'type': 'object',
      'properties': {
        'action': {'type': 'string', 'enum': ['polish', 'skip']},
        'text': {'type': 'string'},
      },
      'required': ['action'],
    },
    'promptTemplate': '你是润色助手 {{text}}',
    'maxTokens': 128,
    'temp': 0.3,
  });
  final sig = await _sign(id, version, true, '', manifestJson);
  return SkillManifestEntry(
    id: id,
    version: version,
    enabled: true,
    minClientVersion: '',
    manifestJson: manifestJson,
    signature: sig,
  );
}

Future<String> _sign(
  String id,
  String version,
  bool enabled,
  String minVer,
  String manifestJson,
) async {
  final privDer = base64Decode(_testPrivateKeyB64);
  final seed = privDer.sublist(privDer.length - 32);
  final alg = Ed25519();
  final priv = await alg.newKeyPairFromSeed(seed);
  final message = utf8.encode(
    ManifestSecurity.canonicalize(id, version, enabled, minVer, manifestJson),
  );
  final sig = await alg.sign(message, keyPair: priv);
  return base64Encode(sig.bytes);
}

ProviderContainer _container(
  SharedPreferences prefs,
  _FakeExternalQueryRepository repo,
  ManifestSkillRegistry registry,
) {
  return ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      externalQueryRepositoryProvider.overrideWithValue(repo),
      manifestSkillRegistryProvider.overrideWithValue(registry),
    ],
  );
}

/// 构造一个空的 SkillRegistry + 注入的 ManifestSkillRegistry。
ManifestSkillRegistry _registry(_FakeExternalQueryRepository repo) =>
    ManifestSkillRegistry(repo, InMemorySkillRegistry());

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
    final entry = await _signedEntry();
    final repo = _FakeExternalQueryRepository()
      ..manifests = [entry]
      ..versionHash = 'v1';
    final registry = _registry(repo);
    await registry.refresh(); // 缓存 hash='v1'
    await registry.setServerVersionHash('v1'); // 登录下发 hash 与缓存一致
    final container = _container(prefs, repo, registry);
    addTearDown(container.dispose);
    final before = repo.listSkillsCallCount; // 1（refresh）

    await const ManifestSkillsRefreshStep().execute(_ctx(container));

    expect(repo.listSkillsCallCount, before, reason: 'hash 一致不应拉取');
  });

  test('无缓存 -> 补偿首拉一次并注册', () async {
    final entry = await _signedEntry();
    final repo = _FakeExternalQueryRepository()
      ..manifests = [entry]
      ..versionHash = 'v2';
    final registry = _registry(repo); // 未 refresh，无缓存
    await registry.setServerVersionHash('v2');
    final container = _container(prefs, repo, registry);
    addTearDown(container.dispose);

    await const ManifestSkillsRefreshStep().execute(_ctx(container));

    expect(repo.listSkillsCallCount, 1, reason: '无缓存应拉取一次');
  });

  test('拉取失败 -> execute 抛出（由补偿框架 catch 记入 ctx.errors，不中断）', () async {
    final repo = _FakeExternalQueryRepository()
      ..throwError = const NetworkException('服务不可用', code: 1601);
    final registry = _registry(repo);
    final container = _container(prefs, repo, registry);
    addTearDown(container.dispose);

    await expectLater(
      const ManifestSkillsRefreshStep().execute(_ctx(container)),
      throwsA(isA<NetworkException>()),
    );
  });
}
