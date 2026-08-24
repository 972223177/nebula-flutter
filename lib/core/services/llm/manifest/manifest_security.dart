/// Manifest 安全校验（Skill 动态化 §四阶段二 / §6.4）。
///
/// 三道安全门，全部通过才允许 [ManifestSkill] 注册进 [SkillRegistry]：
/// ① **Ed25519 验签**：验证后端对 `id+version+enabled+min_client_version+
///    manifest_json` 规范化序列的签名，防篡改 `enabled`（加载开关）与
///    `min_client_version`（版本门槛）——这两个字段不在 manifest 内部，单独签名
///    才防篡改（后端 `SkillManifestSigner` 同规范）。
/// ② **资源上限钳制**：maxTokens ≤ 1024、temp ∈ [0,2]、promptTemplate ≤ 8KB、
///    manifest 整体 ≤ 64KB。
/// ③ **mode↔riskLevel 一致性**：`externalCall` 仅 low、`singleLlmWithFilter` 需
///    medium/high、`reactLoop` 仅 high。
///
/// [involvesLLM] 由 executionMode 推导（externalCall → false，其余 → true），
/// 防服务端误标绕过审批闸门（requiresApproval = riskLevel != low || involvesLLM）。
///
/// 本文件为纯 Dart，**不 import package:flutter**。
library;

import 'dart:convert';

import 'package:cryptography/cryptography.dart';

import 'package:nebula_flutter/core/services/llm/core/skill.dart';
import 'package:nebula_flutter/core/services/llm/manifest/manifest_public_key.dart';
import 'package:nebula_flutter/core/services/llm/manifest/skill_manifest.dart';

/// Manifest 校验结果（sealed：通过 / 拒绝，拒绝携带原因）。
sealed class ManifestValidation {
  const ManifestValidation();
}

/// 校验通过，可注册。
final class ManifestValidationPass extends ManifestValidation {
  const ManifestValidationPass();
}

/// 校验拒绝，[reason] 说明原因（验签失败 / 超限 / mode 不一致）。
final class ManifestValidationReject extends ManifestValidation {
  final String reason;
  const ManifestValidationReject(this.reason);
}

/// Manifest 安全校验器。
class ManifestSecurity {
  const ManifestSecurity._();

  /// 资源上限（§6.4 / 后端 §7.3）。
  static const int maxTokensLimit = 1024;
  static const double tempMin = 0.0;
  static const double tempMax = 2.0;
  static const int promptTemplateBytesLimit = 8 * 1024; // 8KB
  static const int manifestTotalBytesLimit = 64 * 1024; // 64KB

  /// 校验下发条目（含签名与加载开关）与解析出的 [manifest]。
  ///
  /// [id] / [version] / [enabled] / [minClientVersion] / [signature] /
  /// [manifestJson] 为**下发条目原始字段**（来自 `SkillManifestEntry`），
  /// [manifest] 为 [SkillManifest.fromJson] 的解析产物。
  ///
  /// **验签必须用后端下发的原始 [manifestJson] 字符串**，而非反序列化再序列化
  /// 的重建结果（字段顺序/空白漂移会导致验签失败）。返回 [ManifestValidationPass]
  /// / [ManifestValidationReject]。
  static Future<ManifestValidation> validate({
    required String id,
    required String version,
    required bool enabled,
    required String minClientVersion,
    required String signature,
    required String manifestJson,
    required SkillManifest manifest,
  }) async {
    // ① 加载开关：enabled=false 直接拒绝。
    if (!enabled) return const ManifestValidationReject('manifest 已禁用');

    // ① 验签：对规范化序列验签（防篡改 enabled / min_client_version / manifest_json）。
    if (signature.isEmpty) {
      return const ManifestValidationReject('manifest 缺签名');
    }
    final verified = await _verifySignature(
      id: id,
      version: version,
      enabled: enabled,
      minClientVersion: minClientVersion,
      manifestJson: manifestJson,
      signature: signature,
    );
    if (!verified) {
      return const ManifestValidationReject('manifest 验签失败');
    }

    // ② 资源上限钳制。
    if ((manifest.maxTokens ?? 0) > maxTokensLimit) {
      return ManifestValidationReject('maxTokens 超限: ${manifest.maxTokens}');
    }
    final temp = manifest.temp;
    if (temp != null && (temp < tempMin || temp > tempMax)) {
      return ManifestValidationReject('temp 越界: $temp');
    }
    if (utf8.encode(manifest.promptTemplate).length > promptTemplateBytesLimit) {
      return const ManifestValidationReject('promptTemplate 超限');
    }
    if (utf8.encode(manifestJson).length > manifestTotalBytesLimit) {
      return const ManifestValidationReject('manifest 总大小超限');
    }

    // ③ mode↔riskLevel 一致性。
    // 仅 externalCall（只读）与 reactLoop（工具+审批）有强制 risk 约束；
    // singleLlm* / streamChat 允许 low/medium/high——审批由 requiresApproval
    // （= risk != low || involvesLLM）独立控制，不在此强制。
    final mode = manifest.executionMode;
    final risk = manifest.riskLevel;
    final ok = switch (mode) {
      ExecutionMode.externalCall => risk == SkillRiskLevel.low,
      ExecutionMode.reactLoop => risk == SkillRiskLevel.high,
      ExecutionMode.singleLlm ||
      ExecutionMode.singleLlmWithFilter ||
      ExecutionMode.streamChat =>
        true,
    };
    if (!ok) {
      return ManifestValidationReject(
        'executionMode=${mode.name} 与 riskLevel=${risk.name} 不一致',
      );
    }

    return const ManifestValidationPass();
  }

  /// 校验 manifest（无 proto entry 上下文，用于内置兜底 manifest 本地校验）。
  ///
  /// 仅做资源钳制 + mode 一致性（内置兜底无需验签）。
  static ManifestValidation validateManifest(SkillManifest manifest) {
    if ((manifest.maxTokens ?? 0) > maxTokensLimit) {
      return ManifestValidationReject('maxTokens 超限: ${manifest.maxTokens}');
    }
    final temp = manifest.temp;
    if (temp != null && (temp < tempMin || temp > tempMax)) {
      return ManifestValidationReject('temp 越界: $temp');
    }
    if (utf8.encode(manifest.promptTemplate).length > promptTemplateBytesLimit) {
      return const ManifestValidationReject('promptTemplate 超限');
    }
    final mode = manifest.executionMode;
    final risk = manifest.riskLevel;
    final ok = switch (mode) {
      ExecutionMode.externalCall => risk == SkillRiskLevel.low,
      ExecutionMode.reactLoop => risk == SkillRiskLevel.high,
      ExecutionMode.singleLlm ||
      ExecutionMode.singleLlmWithFilter ||
      ExecutionMode.streamChat =>
        true,
    };
    if (!ok) {
      return ManifestValidationReject(
        'executionMode=${mode.name} 与 riskLevel=${risk.name} 不一致',
      );
    }
    return const ManifestValidationPass();
  }

  /// 对规范化序列做 Ed25519 验签（与后端 [SkillManifestSigner] 同算法）。
  static Future<bool> _verifySignature({
    required String id,
    required String version,
    required bool enabled,
    required String minClientVersion,
    required String manifestJson,
    required String signature,
  }) async {
    try {
      final canonical = canonicalize(
        id,
        version,
        enabled,
        minClientVersion,
        manifestJson,
      );
      final message = utf8.encode(canonical);
      final sigBytes = base64Decode(signature);

      // 从内置公钥（SPKI DER）提取 32 字节 Ed25519 公钥点。
      final pubDer = base64Decode(ManifestPublicKey.base64);
      final pubPoint = pubDer.sublist(pubDer.length - 32);
      if (pubPoint.length != 32) return false;

      final alg = Ed25519();
      final sig = Signature(
        sigBytes,
        publicKey: SimplePublicKey(pubPoint, type: KeyPairType.ed25519),
      );
      return await alg.verify(message, signature: sig);
    } catch (_) {
      return false; // 任何解码/验签异常 → 拒绝。
    }
  }

  /// 重建规范化序列（与后端 `SkillManifestSigner.canonicalize` 完全一致）：
  /// `id=...|version=...|enabled=...|minClientVersion=...|manifestJson=...`
  ///（字段名=值 以 `|` 分隔，顺序固定）。
  static String canonicalize(
    String id,
    String version,
    bool enabled,
    String minClientVersion,
    String manifestJson,
  ) {
    return 'id=$id'
        '|version=$version'
        '|enabled=$enabled'
        '|minClientVersion=$minClientVersion'
        '|manifestJson=$manifestJson';
  }
}
