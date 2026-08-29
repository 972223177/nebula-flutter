// ManifestSkillRegistry 单测（MAJOR-01 修复：刷新时注销「旧有、新无」的动态 skill）。
//
// 覆盖：
// 1. 后端下线某 skill 后 refresh，旧 skill 被 unregister（不再可被 Agent 查到）；
// 2. 全部验签失败时 refresh，旧 skill 全部被注销；
// 3. 同名 skill 版本更新后仍注册（不被误注销）。
//
// 命令铁律：本项目统一用 `flutter test`（禁止 `dart test`）。
library;

import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec.dart';
import 'package:nebula_flutter/core/services/llm/core/skill.dart';
import 'package:nebula_flutter/core/services/llm/external/external_query_repository.dart';
import 'package:nebula_flutter/core/services/llm/manifest/manifest_skill_registry.dart';
import 'package:nebula_flutter/core/services/llm/manifest/manifest_security.dart';
import 'package:nebula_flutter/core/services/llm/core/skill_registry.dart';
import 'package:nebula_flutter/generated/nebula/external/skill_manifest.pb.dart';

/// 代码版内置 skill 桩（模拟 PolishSkill，name='polish'）。
class _BuiltinPolishSkill extends Skill {
  @override
  String get id => 'polish';

  @override
  String get name => 'polish';

  @override
  String get version => '1.0.0';

  @override
  String get description => '内置润色';

  @override
  bool get involvesLLM => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoopCodec implements GrpcCodec {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeGateway extends ExternalQueryRepository {
  _FakeGateway() : super(_NoopCodec());

  List<SkillManifestEntry> manifests = [];
  String versionHash = 'v1';

  @override
  Future<ListSkillManifestsResult> listSkills({List<String>? ids}) async {
    return ListSkillManifestsResult(
      manifests: manifests,
      skillsVersionHash: versionHash,
    );
  }
}

/// 与内置公钥配对的测试私钥（见 manifest_security_test）。
const String _testPrivateKeyB64 =
    'MC4CAQAwBQYDK2VwBCIEIFNbvQse6w8W7Quke40RQAIA3AD0z+ZexApSgfey1XOq';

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

/// 生成一个合法签名的 manifest entry。
Future<SkillManifestEntry> _signedEntry({
  required String id,
  String version = '1.0.0',
  String executionMode = 'singleLlm',
  String riskLevel = 'low',
}) async {
  final manifestJson = const JsonEncoder().convert({
    'id': id,
    'version': version,
    'description': 'skill $id',
    'riskLevel': riskLevel,
    'executionMode': executionMode,
    'isStreaming': false,
    'inputSchema': {
      'type': 'object',
      'properties': {
        'text': {'type': 'string'},
      },
    },
    'outputSchema': {
      'type': 'object',
      'properties': {
        'text': {'type': 'string'},
      },
    },
    'promptTemplate': '你是助手 {{text}}',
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

void main() {
  test('refresh 后下线某 skill，旧 skill 被 unregister（MAJOR-01）', () async {
    final gateway = _FakeGateway();
    final registry = InMemorySkillRegistry();
    final mr = ManifestSkillRegistry(gateway, registry);

    // 首轮：注册 polish + reply 两个 skill。
    gateway.manifests = [
      await _signedEntry(id: 'polish'),
      await _signedEntry(id: 'reply'),
    ];
    gateway.versionHash = 'v1';
    await mr.refresh();
    expect(registry.get('polish'), isNotNull);
    expect(registry.get('reply'), isNotNull);

    // 次轮：后端下线 reply，仅剩 polish。
    gateway.manifests = [await _signedEntry(id: 'polish')];
    gateway.versionHash = 'v2';
    await mr.refresh();

    expect(registry.get('polish'), isNotNull,
        reason: '仍在下线的 skill 应继续注册');
    expect(registry.get('reply'), isNull,
        reason: '已下线的 skill 应被 unregister，Agent 不可再查到');
  });

  test('refresh 全部验签失败时，旧 skill 全部被注销', () async {
    final gateway = _FakeGateway();
    final registry = InMemorySkillRegistry();
    final mr = ManifestSkillRegistry(gateway, registry);

    // 首轮：注册一个合法 skill。
    gateway.manifests = [await _signedEntry(id: 'polish')];
    gateway.versionHash = 'v1';
    await mr.refresh();
    expect(registry.get('polish'), isNotNull);

    // 次轮：下发一条验签必失败的 entry（签名与内容不匹配）。
    final tampered = await _signedEntry(id: 'polish');
    final forged = SkillManifestEntry(
      id: tampered.id,
      version: tampered.version,
      enabled: tampered.enabled,
      minClientVersion: tampered.minClientVersion,
      manifestJson: tampered.manifestJson,
      signature: 'AA==', // 非法签名
    );
    gateway.manifests = [forged];
    gateway.versionHash = 'v2';
    await mr.refresh();

    expect(registry.get('polish'), isNull,
        reason: '全部验签失败后，旧 skill 不应残留在注册表内');
  });

  test('同名 skill 版本更新后仍注册（不被误注销）', () async {
    final gateway = _FakeGateway();
    final registry = InMemorySkillRegistry();
    final mr = ManifestSkillRegistry(gateway, registry);

    gateway.manifests = [await _signedEntry(id: 'polish', version: '1.0.0')];
    gateway.versionHash = 'v1';
    await mr.refresh();
    expect(registry.get('polish'), isNotNull);

    // 同名 skill 版本升级。
    gateway.manifests = [await _signedEntry(id: 'polish', version: '1.1.0')];
    gateway.versionHash = 'v2';
    await mr.refresh();

    expect(registry.get('polish'), isNotNull,
        reason: '同名 skill 升级后应继续注册（register 同名覆盖）');
  });

  test('动态 skill 覆盖代码版后下线，应恢复代码版（不误删内置兜底）', () async {
    final gateway = _FakeGateway();
    final registry = InMemorySkillRegistry();
    final builtin = _BuiltinPolishSkill();
    registry.register(builtin); // 模拟 skillRegistryProvider 注册的代码版 PolishSkill
    final mr = ManifestSkillRegistry(gateway, registry);

    // 后端下发同名动态 polish，覆盖代码版。
    gateway.manifests = [await _signedEntry(id: 'polish')];
    gateway.versionHash = 'v1';
    await mr.refresh();
    final dynamicSkill = registry.get('polish');
    expect(dynamicSkill, isNotNull);
    expect(dynamicSkill, isNot(same(builtin)),
        reason: '动态 polish 应覆盖代码版');

    // 后端下线 polish（清单为空）。
    gateway.manifests = [];
    gateway.versionHash = 'v2';
    await mr.refresh();

    expect(registry.get('polish'), same(builtin),
        reason: '下线动态 polish 后应恢复代码版内置 PolishSkill，而非直接删除');
  });

  test('纯动态 skill 下线后直接 unregister（无代码版备份）', () async {
    final gateway = _FakeGateway();
    final registry = InMemorySkillRegistry();
    final mr = ManifestSkillRegistry(gateway, registry);

    gateway.manifests = [await _signedEntry(id: 'search')];
    gateway.versionHash = 'v1';
    await mr.refresh();
    expect(registry.get('search'), isNotNull);

    // 下线 search（无代码版同名）。
    gateway.manifests = [];
    gateway.versionHash = 'v2';
    await mr.refresh();

    expect(registry.get('search'), isNull,
        reason: '纯动态 skill 下线后应直接 unregister');
  });
}
