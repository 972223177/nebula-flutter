import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/llm/manifest/manifest_security.dart';
import 'package:nebula_flutter/core/services/llm/manifest/skill_manifest.dart';

/// 与内置公钥配对的私钥（文档 §五配套核对表）。仅测试用——验证验签闭环与防篡改。
const String _testPrivateKeyB64 =
    'MC4CAQAwBQYDK2VwBCIEIFNbvQse6w8W7Quke40RQAIA3AD0z+ZexApSgfey1XOq';

/// 生成 polish 样例的 manifest JSON（字段与后端 §2.1 对齐）。
Map<String, dynamic> _polishJson({int? maxTokens}) => {
      'id': 'polish',
      'version': '1.2.0',
      'description': '优化输入',
      'riskLevel': 'low',
      'executionMode': 'singleLlmWithFilter',
      'isStreaming': false,
      'inputSchema': {
        'type': 'object',
        'properties': {
          'text': {'type': 'string'},
          'style': {'type': 'string', 'enum': ['natural', 'formal']},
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
      'styleMapping': {'natural': '自然', 'formal': '正式'},
      'filterConfig': {'enabled': true, 'maxLength': 200},
      'maxTokens': maxTokens ?? 128,
      'temp': 0.3,
    };

SkillManifest _polishManifest({int? maxTokens}) =>
    SkillManifest.fromJson(_polishJson(maxTokens: maxTokens));

String _json(Map<String, dynamic> json) => const JsonEncoder().convert(json);

/// 用测试私钥对规范化序列签名（与后端签名算法一致）。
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

void main() {
  group('ManifestSecurity.validate 验签', () {
    test('合法签名通过', () async {
      final manifestJson = _json(_polishJson());
      final sig = await _sign('polish', '1.2.0', true, '', manifestJson);
      final v = await ManifestSecurity.validate(
        id: 'polish',
        version: '1.2.0',
        enabled: true,
        minClientVersion: '',
        signature: sig,
        manifestJson: manifestJson,
        manifest: _polishManifest(),
      );
      expect(v, isA<ManifestValidationPass>());
    });

    test('篡改 manifest_json 验签失败', () async {
      final manifestJson = _json(_polishJson());
      final sig = await _sign('polish', '1.2.0', true, '', manifestJson);
      final tampered =
          manifestJson.replaceAll('singleLlmWithFilter', 'reactLoop');
      final v = await ManifestSecurity.validate(
        id: 'polish',
        version: '1.2.0',
        enabled: true,
        minClientVersion: '',
        signature: sig,
        manifestJson: tampered,
        manifest: _polishManifest(),
      );
      expect(v, isA<ManifestValidationReject>());
    });

    test('篡改 enabled 加载开关验签失败', () async {
      final manifestJson = _json(_polishJson());
      final sig = await _sign('polish', '1.2.0', true, '', manifestJson);
      final v = await ManifestSecurity.validate(
        id: 'polish',
        version: '1.2.0',
        enabled: false, // 被篡改 → 验签应失败
        minClientVersion: '',
        signature: sig,
        manifestJson: manifestJson,
        manifest: _polishManifest(),
      );
      expect(v, isA<ManifestValidationReject>());
    });

    test('enabled=false 直接拒绝', () async {
      final manifestJson = _json(_polishJson());
      final sig = await _sign('polish', '1.2.0', false, '', manifestJson);
      final v = await ManifestSecurity.validate(
        id: 'polish',
        version: '1.2.0',
        enabled: false,
        minClientVersion: '',
        signature: sig,
        manifestJson: manifestJson,
        manifest: _polishManifest(),
      );
      expect(v, isA<ManifestValidationReject>());
    });

    test('缺签名拒绝', () async {
      final manifestJson = _json(_polishJson());
      final v = await ManifestSecurity.validate(
        id: 'polish',
        version: '1.2.0',
        enabled: true,
        minClientVersion: '',
        signature: '',
        manifestJson: manifestJson,
        manifest: _polishManifest(),
      );
      expect(v, isA<ManifestValidationReject>());
    });
  });

  group('ManifestSecurity.validateManifest 资源钳制 + mode 一致性', () {
    test('maxTokens 超限拒绝', () {
      final manifest = _polishManifest(maxTokens: 2048);
      final v = ManifestSecurity.validateManifest(manifest);
      expect(v, isA<ManifestValidationReject>());
    });

    test('externalCall 配 medium risk 拒绝', () {
      final manifest = SkillManifest.fromJson({
        'id': 'svc',
        'version': '1.0.0',
        'description': '外部',
        'riskLevel': 'medium',
        'executionMode': 'externalCall',
        'inputSchema': {
          'type': 'object',
          'properties': {'q': {'type': 'string'}},
          'required': [],
        },
        'outputSchema': {
          'type': 'object',
          'properties': {},
          'required': [],
        },
      });
      final v = ManifestSecurity.validateManifest(manifest);
      expect(v, isA<ManifestValidationReject>());
    });

    test('reactLoop 配 medium risk 拒绝', () {
      final manifest = SkillManifest.fromJson({
        'id': 'assistant',
        'version': '1.0.0',
        'description': 'reAct',
        'riskLevel': 'medium',
        'executionMode': 'reactLoop',
        'inputSchema': {
          'type': 'object',
          'properties': {'q': {'type': 'string'}},
          'required': [],
        },
        'outputSchema': {
          'type': 'object',
          'properties': {},
          'required': [],
        },
      });
      final v = ManifestSecurity.validateManifest(manifest);
      expect(v, isA<ManifestValidationReject>());
    });

    test('singleLlmWithFilter 配 low risk 通过（polish 真实场景）', () {
      final v = ManifestSecurity.validateManifest(_polishManifest());
      expect(v, isA<ManifestValidationPass>());
    });

    test('singleLlm 配 low risk 通过', () {
      final manifest = SkillManifest.fromJson({
        'id': 'reply',
        'version': '1.0.0',
        'description': '回复',
        'riskLevel': 'low',
        'executionMode': 'singleLlm',
        'inputSchema': {
          'type': 'object',
          'properties': {'text': {'type': 'string'}},
          'required': ['text'],
        },
        'outputSchema': {
          'type': 'object',
          'properties': {'text': {'type': 'string'}},
          'required': ['text'],
        },
      });
      final v = ManifestSecurity.validateManifest(manifest);
      expect(v, isA<ManifestValidationPass>());
    });
  });
}
