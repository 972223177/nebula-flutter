/// ManifestSkillRegistry：远程 Skill Manifest 动态发现、校验与注册（Skill 动态化 §三/§四）。
///
/// 从 [ExternalServiceGateway.listSkills] 拉取 Skill Manifest 清单，逐条：
/// ① [ManifestSecurity.validate] 验签 + 资源钳制 + mode 一致性；
/// ② [SkillManifest.fromJson] 解析为 [SkillManifest]；
/// ③ 映射为 [ManifestSkill] 并 [SkillRegistry.register] 供 Agent/Executor 零改动调用。
///
/// **缓存策略完整镜像 [NebulaServiceRegistry]**（tools 先例）：
/// - [setServerVersionHash] 注入登录/注册下发的 skills_version_hash；
/// - `refresh()`：已有缓存且 hash 匹配 → 直接用缓存，**不再调 external/skills/list**；
/// - hash 变化（后端发版后重登）→ 主动刷新一次；
/// - 无缓存（首启/清缓存）→ 拉取一次；
/// - **故障兜底**：刷新失败有旧缓存继续用旧缓存，仅无缓存时上抛 [AppException]。
/// - **覆盖规则**：list 返回的 enabled 条目无条件覆盖本地（即使版本回退），
///   仅 hash 一致时跳过——避免本地高版本残留对抗回滚意图。
///
/// 本文件为纯 Dart，**不 import package:flutter**。
library;

import 'dart:convert';

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'package:nebula_flutter/core/error/app_exceptions.dart';
import 'package:nebula_flutter/core/services/llm/core/skill.dart' show Skill;
import 'package:nebula_flutter/core/services/llm/core/skill_registry.dart';
import 'package:nebula_flutter/core/services/llm/external/external_query_repository.dart';
import 'package:nebula_flutter/core/services/llm/manifest/manifest_react_loop_port.dart';
import 'package:nebula_flutter/core/services/llm/manifest/manifest_security.dart';
import 'package:nebula_flutter/core/services/llm/manifest/manifest_skill.dart';
import 'package:nebula_flutter/core/services/llm/manifest/output_filter_port.dart';
import 'package:nebula_flutter/core/services/llm/manifest/skill_manifest.dart';
import 'package:nebula_flutter/generated/nebula/external/skill_manifest.pb.dart';

/// Skill Manifest 注册表。
final class ManifestSkillRegistry {
  /// 默认缓存 TTL（仅未设置 server hash 时作为退化过期判定，同 tools 先例）。
  static const Duration defaultTtl = Duration(minutes: 5);

  final ExternalServiceGateway _gateway;
  final SkillRegistry _registry;

  /// 输出过滤端口（singleLlmWithFilter mode 注入）。
  final OutputFilterPort? _outputFilter;

  /// ReAct 循环端口（reactLoop mode 注入）。
  final ManifestReactLoopPort? _reactLoop;

  /// TTL（测试可覆盖为短时长）。
  final Duration ttl;

  /// 已解析并注册的 Skill（按 manifest id 索引）。
  final Map<String, ManifestSkill> _skills = {};

  /// 已注册进 [_registry] 的动态 skill 名集合（用于刷新时注销「旧有、新无」
  /// 的条目）。[SkillRegistry] 无「全量替换」语义，须逐个 unregister 保持同步。
  final Set<String> _registeredNames = {};

  /// 动态 skill 覆盖代码版 skill 前，被覆盖的原 skill 备份（按名索引）。
  ///
  /// M1「同名覆盖」设计：动态 polish manifest 会覆盖代码版 PolishSkill。当后端
  /// 后续下线该动态 skill 时，不能简单 unregister（那会把代码版也一并删除、
  /// 丢失兜底能力），而应**恢复备份的代码版**。null 表示该名此前无代码版
  /// （纯动态 skill），下线时直接 unregister。
  final Map<String, Skill?> _shadowed = {};

  String? _versionHash;
  DateTime? _fetchedAt;

  /// 登录/注册下发的最新 skills_version_hash（外部注入）。
  String? _serverVersionHash;

  /// 刷新成功后持久化回调（组合根注入，写回 [SkillManifestVersionHashStore]）。
  void Function(ListSkillManifestsResult result)? onManifestsRefreshed;

  ManifestSkillRegistry(
    this._gateway,
    this._registry, {
    this._outputFilter,
    this._reactLoop,
    this.ttl = defaultTtl,
  });

  /// 从持久化的 [ListSkillManifestsResult] 恢复缓存（app 重启后调用）。
  ///
  /// 恢复 `_skills` / `_versionHash` / `_fetchedAt`，使 [refresh] 在已缓存且
  /// hash 匹配时直接命中。清单为空时忽略（保持无缓存态，由首次拉取填充）。
  /// **恢复也须过验签**——磁盘缓存可能被篡改，不能信任。
  Future<void> restoreFromResult(ListSkillManifestsResult result) async {
    if (result.manifests.isEmpty) return;
    final loaded = await _processEntries(result.manifests);
    if (loaded.isEmpty) {
      // 全部验签失败 → 保持无缓存态，并清空先前注册（防御重复调用场景）。
      _skills.clear();
      _reconcileRegistry(const {});
      return;
    }
    _skills.clear();
    _skills.addAll(loaded);
    _reconcileRegistry(loaded.keys.toSet());
    _versionHash = result.skillsVersionHash;
    _fetchedAt = DateTime.now();
  }

  /// 注入登录/注册下发的 skills_version_hash。
  ///
  /// 仅当已有缓存且缓存 hash 与 server hash 不一致（服务端发版后重登）时主动
  /// 刷新一次；hash 一致则保持缓存不动。传 null 表示清除（登出），不刷新。
  Future<void> setServerVersionHash(String? hash) async {
    final normalized = (hash == null || hash.isEmpty) ? null : hash;
    _serverVersionHash = normalized;
    if (_skills.isNotEmpty && _versionHash != normalized) {
      await _refreshQuietly();
    }
  }

  /// 强制拉取清单并刷新缓存与注册表。
  ///
  /// strict：`_gateway.listSkills()` 抛 [AppException] 时上抛（不 try-catch）。
  /// 成功则逐条验签 → 注册 → 触发 [onManifestsRefreshed] 持久化。
  Future<List<ManifestSkill>> refresh() async {
    final resp = await _gateway.listSkills();
    final loaded = await _processEntries(resp.manifests);
    // 覆盖规则：无条件用最新清单（含版本回退），仅 hash 一致时上层跳过拉取。
    _skills.clear();
    _skills.addAll(loaded);
    // 注销「旧有、新无」的动态 skill，保持注册表与最新清单同步（MAJOR-01）。
    _reconcileRegistry(loaded.keys.toSet());
    _versionHash = resp.skillsVersionHash;
    _fetchedAt = DateTime.now();
    onManifestsRefreshed?.call(resp);
    return List.unmodifiable(loaded.values);
  }

  /// 获取已注册的 Skill 清单（缓存优先，推理前不再每次调 list）。
  ///
  /// 缓存判定由 [serverVersionHash] 驱动（同 [NebulaServiceRegistry]）：
  /// - 设置了 server hash：缓存 `_versionHash == serverHash` → 直接返回缓存；
  /// - 未设置 server hash：退化为 [ttl] 过期判定；
  /// - **故障兜底**：刷新失败有旧缓存返回旧缓存，仅无缓存时上抛。
  Future<List<ManifestSkill>> getSkills() async {
    if (_skills.isNotEmpty && !_needsRefresh()) {
      return List.unmodifiable(_skills.values);
    }
    try {
      return await refresh();
    } on AppException {
      if (_skills.isNotEmpty) {
        return List.unmodifiable(_skills.values);
      }
      rethrow; // 无缓存 → strict 上抛。
    }
  }

  /// 是否已拉取过缓存（无论是否过期）。
  bool get hasCached => _skills.isNotEmpty;

  /// 当前已注册的 Skill（测试钩子，不触发 RPC）。
  @visibleForTesting
  Map<String, ManifestSkill> get cachedSkills => _skills;

  /// 处理条目：逐条验签 + 解析 + 映射为 ManifestSkill（并注册进 registry）。
  ///
  /// 单条验签失败则拒绝该条（**不可降级为忽略继续**，文档 §四-④），返回成功集合。
  Future<Map<String, ManifestSkill>> _processEntries(
    List<SkillManifestEntry> entries,
  ) async {
    final result = <String, ManifestSkill>{};
    for (final entry in entries) {
      final skill = await _tryBuildSkill(entry);
      if (skill == null) continue; // 验签/解析失败 → 拒绝该条。
      result[skill.name] = skill;
    }
    return result;
  }

  Future<ManifestSkill?> _tryBuildSkill(SkillManifestEntry entry) async {
    // ① 解析 manifest_json。
    final SkillManifest manifest;
    try {
      manifest = SkillManifest.fromJson(_decodeJson(entry.manifestJson));
    } catch (_) {
      return null; // JSON/方言非法 → 拒绝。
    }

    // ② 安全校验（验签 + 资源钳制 + mode 一致性）。
    final validation = await ManifestSecurity.validate(
      id: entry.id,
      version: entry.version,
      enabled: entry.enabled,
      minClientVersion: entry.minClientVersion,
      signature: entry.signature,
      manifestJson: entry.manifestJson,
      manifest: manifest,
    );
    if (validation is ManifestValidationReject) {
      return null; // 拒绝加载该 manifest。
    }

    // ③ 映射为 ManifestSkill 并注册。
    final skill = ManifestSkill(
      manifest: manifest,
      outputFilter: _outputFilter,
      externalGateway: _gateway,
      reactLoop: _reactLoop,
    );
    // 覆盖前备份被覆盖的代码版 skill（M1 同名覆盖设计）：若后续后端下线该
    // 动态 skill，须恢复代码版而非直接删除（否则丢失内置兜底能力）。
    // 仅首次覆盖时备份——重复 refresh 同名 skill 时保留最初的代码版备份，
    // 避免备份被上一次的动态实例覆盖（下线恢复时应回到代码版而非旧动态版）。
    if (!_shadowed.containsKey(skill.name)) {
      _shadowed[skill.name] = _registry.get(skill.name);
    }
    _registry.register(skill);
    return skill;
  }

  /// 注销「旧有、新无」的动态 skill，保持 [_registry] 与最新清单同步。
  ///
  /// [keep] 为本轮成功构建的 skill 名集合；凡先前注册过、本轮不再出现者：
  /// - 若注册时覆盖过代码版 skill（[_shadowed] 有备份）→ 恢复代码版；
  /// - 否则（纯动态 skill）→ unregister。
  /// 避免后端下线/禁用/验签失败的 skill 残留在注册表内、仍可被 Agent 查到并
  /// 执行（MAJOR-01 修复），同时不误删内置兜底 skill。
  void _reconcileRegistry(Set<String> keep) {
    final stale = _registeredNames.difference(keep);
    for (final name in stale) {
      final shadowed = _shadowed[name];
      if (shadowed != null) {
        _registry.register(shadowed); // 恢复被覆盖的代码版 skill。
      } else {
        _registry.unregister(name);
      }
      _shadowed.remove(name);
    }
    _registeredNames
      ..clear()
      ..addAll(keep);
  }

  bool _needsRefresh() {
    if (_skills.isEmpty) return true;
    final serverHash = _serverVersionHash;
    if (serverHash != null) {
      return _versionHash != serverHash;
    }
    return _isExpired();
  }

  bool _isExpired() {
    final fetched = _fetchedAt;
    if (fetched == null) return true;
    return DateTime.now().difference(fetched) > ttl;
  }

  Future<void> _refreshQuietly() async {
    try {
      await refresh();
    } on AppException {
      // hash 变化的主动刷新失败：静默，后续 getSkills 有旧缓存则继续用。
    }
  }

  /// 安全解码 JSON；失败抛 [FormatException] 由调用方捕获。
  Map<String, dynamic> _decodeJson(String raw) {
    final decoded = jsonDecode(raw);
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
    throw const FormatException('manifest_json 顶层必须为 object');
  }
}
