/// NebulaServiceRegistry：外部服务动态发现与缓存（Phase 10，FC-02）。
///
/// 从 [ExternalQueryRepository.listTools] 动态拉取 `Tool`（MCP 对齐），映射为
/// [NebulaService] 列表，带 **5 分钟 TTL 缓存** + **versionHash 失效检测**——
/// 后端新增服务时，经 versionHash 变化检测强制刷新，实现「客户端零发版」（AC8）。
///
/// **MCP 对齐（2026-08-11）**：后端已从 `external/list_services`+`ServiceDescriptor`
/// 迁移到 `external/tools/list`+`Tool`，本类改用 [listTools]/[resp.tools]/
/// [NebulaService.fromTool]。
///
/// 设计要点：
/// - **strict 不 try-catch**：`listTools()` 抛 [AppException] 时原样上抛
///   （错误传播铁律，registry 自身不重试风暴，T-10-03 accept）。
/// - 缓存 TTL 用常量 5 分钟（[ttl]），可经构造覆盖（测试用短 TTL）。
/// - [getService] 按 `'svc_$id'` skillId 命中（命名空间铁律）。
/// - [list] 返回不可变快照。
///
/// 本文件为纯 Dart，**不 import package:flutter**。
library;

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'package:nebula_flutter/core/services/llm/external/external_query_repository.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/nebula_service.dart';

/// 外部服务注册表。
final class NebulaServiceRegistry {
  /// 缓存 TTL（默认 5 分钟，对应 AI-SPEC §4b 服务列表缓存策略）。
  static const Duration defaultTtl = Duration(minutes: 5);

  final ExternalQueryRepository _repo;

  /// TTL（测试可覆盖为短时长）。
  final Duration ttl;

  List<NebulaService>? _services;
  String? _versionHash;
  DateTime? _fetchedAt;

  NebulaServiceRegistry(this._repo, {this.ttl = defaultTtl});

  /// 强制拉取服务列表并刷新缓存。
  ///
  /// strict：`_repo.listTools()` 抛 [AppException] 时上抛（不 try-catch）。
  /// 返回刷新后的服务列表。
  Future<List<NebulaService>> refresh() async {
    final resp = await _repo.listTools();
    final services = resp.tools
        .map((t) => NebulaService.fromTool(t, _repo))
        .toList();
    _services = services;
    _versionHash = resp.versionHash;
    _fetchedAt = DateTime.now();
    return services;
  }

  /// 获取服务列表（缓存优先）。
  ///
  /// 缓存未命中或过期时触发 [refresh]；TTL 内返回缓存，不重复 ListServices RPC
  /// （AC8 复用，降低频率）。
  Future<List<NebulaService>> getServices() async {
    if (_services == null || _isExpired()) {
      return refresh();
    }
    return List<NebulaService>.unmodifiable(_services!);
  }

  /// 带 versionHash 失效检测的获取。
  ///
  /// TTL 内：拉取最新 versionHash 与缓存比对，若变化（后端新增/改服务）则刷新，
  /// 否则返回旧缓存；TTL 外：直接 [getServices]。
  Future<List<NebulaService>> getServicesWithVersionCheck() async {
    if (_services == null || _isExpired()) {
      return refresh();
    }
    // TTL 内：显式版本核对
    final resp = await _repo.listTools();
    final newHash = resp.versionHash;
    if (newHash != _versionHash) {
      // 服务端变化 → 刷新缓存
      _services = resp.tools
          .map((t) => NebulaService.fromTool(t, _repo))
          .toList();
      _versionHash = newHash;
      _fetchedAt = DateTime.now();
    }
    return List<NebulaService>.unmodifiable(_services!);
  }

  /// 按 skillId（`'svc_$id'`）命中服务；未找到返回 null。
  Future<NebulaService?> getService(String skillId) async {
    final services = await getServices();
    for (final s in services) {
      if (s.skillId == skillId) return s;
    }
    return null;
  }

  /// 返回服务列表不可变快照。
  Future<List<NebulaService>> list() async {
    final services = await getServices();
    return List<NebulaService>.unmodifiable(services);
  }

  /// 是否已拉取过缓存（无论是否过期）。
  bool get hasCached => _services != null;

  /// 缓存中的服务列表（测试钩子：不触发 RPC，供断言缓存命中）。
  @visibleForTesting
  List<NebulaService>? get cachedServices => _services;

  /// 缓存是否过期。
  bool _isExpired() {
    final fetched = _fetchedAt;
    if (fetched == null) return true;
    return DateTime.now().difference(fetched) > ttl;
  }
}
