/// NebulaServiceRegistry：外部服务动态发现与缓存（Phase 10，FC-02）。
///
/// 从 [ExternalQueryRepository.listTools] 动态拉取 `Tool`（MCP 对齐），映射为
/// [NebulaService] 列表。
///
/// **MCP 对齐（2026-08-11）**：后端已从 `external/list_services`+`ServiceDescriptor`
/// 迁移到 `external/tools/list`+`Tool`，本类改用 [listTools]/[resp.tools]/
/// [NebulaService.fromTool]。
///
/// ## 缓存策略（外部服务工具列表缓存改造，2026-08-16）
///
/// 工具为服务端静态装配，仅在服务端发版时变化。因此缓存有效性由**登录下发
/// 的工具清单版本哈希（[setServerVersionHash]）**驱动，而非时间 TTL：
/// - [setServerVersionHash] 注入登录/注册响应携带的 hash（外部写入
///   [ToolsVersionHashStore]，经组合根注入本类）；
/// - `getServices()`：已有缓存 **且** hash 匹配（未设置 server hash 时退化为
///   TTL 判定）→ 直接用缓存，**推理前不再调用 `external/tools/list`**；
/// - hash 变化（服务端发版后重登，新 hash ≠ 缓存 hash）→ 主动刷新一次；
/// - 无缓存（首启 / 清缓存）→ 拉取一次；
/// - **故障兜底**：`refresh()` 失败时若有旧缓存则继续用旧缓存，不阻塞推理
///   （工具调用失败再提示），仅无缓存时上抛 [AppException]。
///
/// 设计要点：
/// - **strict**：仅「无缓存」时 `listTools()` 抛 [AppException] 上抛；有旧缓存
///   时刷新失败降级返回旧缓存（错误传播铁律在「无缓存」路径保留）。
/// - [getService] 按 `'svc_$id'` skillId 命中（命名空间铁律）。
/// - [list] 返回不可变快照。
///
/// 本文件为纯 Dart，**不 import package:flutter**。
library;

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'package:nebula_flutter/core/error/app_exceptions.dart';
import 'package:nebula_flutter/core/services/llm/external/external_query_repository.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/nebula_service.dart';
import 'package:nebula_flutter/generated/nebula/external/external_service.pb.dart'
    show ListToolsResult;

/// 外部服务注册表。
final class NebulaServiceRegistry {
  /// 缓存 TTL（默认 5 分钟，对应 AI-SPEC §4b 服务列表缓存策略）。
  ///
  /// 仅当未设置 [serverVersionHash]（未登录 / 未注入 hash）时作为退化的缓存
  /// 过期判定；设置 server hash 后缓存有效性由 hash 匹配驱动，不再依赖 TTL。
  static const Duration defaultTtl = Duration(minutes: 5);

  final ExternalQueryRepository _repo;

  /// TTL（测试可覆盖为短时长）。
  final Duration ttl;

  List<NebulaService>? _services;
  String? _versionHash;
  DateTime? _fetchedAt;

  /// 登录/注册下发的最新工具清单版本哈希（外部注入）。
  ///
  /// null 表示未设置（未登录），此时缓存有效性退化为 [ttl] 判定。
  String? _serverVersionHash;

  /// 刷新成功后持久化回调（组合根注入，写回 [ToolsVersionHashStore]）。
  ///
  /// 把 [ListToolsResult] 持久化，使 app 重启后可从磁盘恢复缓存、「首次拉取」
  /// 仅在首次安装 / 清缓存时发生。refresh 成功后触发。
  void Function(ListToolsResult result)? onToolsRefreshed;

  NebulaServiceRegistry(this._repo, {this.ttl = defaultTtl});

  /// 从持久化的 [ListToolsResult] 恢复缓存（app 重启后调用）。
  ///
  /// 恢复 `_services` / `_versionHash` / `_fetchedAt`，使 [getServices] 在
  /// 已缓存且 hash 匹配时直接命中、不再拉取。tools 为空时忽略（保持无缓存态，
  /// 由首次拉取填充）。
  void restoreFromToolsResult(ListToolsResult result) {
    if (result.tools.isEmpty) return;
    _services = result.tools
        .map((t) => NebulaService.fromTool(t, _repo))
        .toList();
    _versionHash = result.versionHash;
    _fetchedAt = DateTime.now();
  }

  /// 注入登录/注册下发的工具清单版本哈希。
  ///
  /// 仅当已有缓存且**缓存的实际 hash 与 server hash 不一致**（服务端发版后
  /// 重登，新 hash ≠ 缓存 hash）时主动刷新一次；hash 一致则保持缓存不动。
  /// 传 null 表示清除（登出），此时不刷新（缓存保留，下次 getServices 因
  /// [serverVersionHash] 为 null 退化为 TTL 判定）。
  ///
  /// 返回 Future：触发刷新时等待完成（供测试断言刷新后结果）；否则立即返回。
  /// 生产调用方（组合根 [ref.listen]）可不 await（fire-and-forget，失败由
  /// [getServices] 兜底旧缓存）。
  Future<void> setServerVersionHash(String? hash) async {
    final normalized = (hash == null || hash.isEmpty) ? null : hash;
    _serverVersionHash = normalized;
    if (_services != null && _versionHash != normalized) {
      // 缓存 hash 与 server hash 不一致 → 主动刷新（失败静默，后续 getServices
      // 有旧缓存则继续用）。
      await _refreshQuietly();
    }
  }

  /// 当前注入的 server hash（测试钩子）。
  @visibleForTesting
  String? get serverVersionHash => _serverVersionHash;

  /// 强制拉取服务列表并刷新缓存。
  ///
  /// strict：`_repo.listTools()` 抛 [AppException] 时上抛（不 try-catch）。
  /// 返回刷新后的服务列表。刷新成功后触发 [onToolsRefreshed]（组合根持久化）。
  Future<List<NebulaService>> refresh() async {
    final resp = await _repo.listTools();
    final services = resp.tools
        .map((t) => NebulaService.fromTool(t, _repo))
        .toList();
    _services = services;
    _versionHash = resp.versionHash;
    _fetchedAt = DateTime.now();
    onToolsRefreshed?.call(resp);
    return services;
  }

  /// 获取服务列表（缓存优先，推理前不再每次调用 tools/list）。
  ///
  /// 返回缓存的条件（满足任一）：
  /// 1. 无缓存 → 刷新（首启拉取一次）；
  /// 2. 有缓存且未过期（见 [getServices]）→ 直接返回缓存，**不调用 listTools**。
  ///
  /// 缓存判定由 [serverVersionHash] 驱动：
  /// - 设置了 server hash：缓存 `_versionHash == serverHash` → 直接返回缓存
  ///   （会话内 hash 不变，**始终命中缓存，推理前零 tools/list 调用**）；
  ///   hash 不匹配（服务端发版）→ 刷新一次。
  /// - 未设置 server hash（未登录）：退化为 [ttl] 过期判定（TTL 内返回缓存，
  ///   过期重拉），保持向后兼容。
  ///
  /// **故障兜底**：刷新失败时若有旧缓存则返回旧缓存（不阻塞推理）；仅无缓存
  /// 时上抛 [AppException]（strict）。
  Future<List<NebulaService>> getServices() async {
    if (_services != null && !_needsRefresh()) {
      return List<NebulaService>.unmodifiable(_services!);
    }
    // 无缓存或需刷新：尝试 refresh，失败且有旧缓存则降级返回旧缓存。
    try {
      return await refresh();
    } on AppException {
      if (_services != null) {
        // 刷新失败但有旧缓存 → 继续用旧缓存（工具调用失败再提示）。
        return List<NebulaService>.unmodifiable(_services!);
      }
      rethrow; // 无缓存 → strict 上抛
    }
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

  /// 是否需要刷新缓存（缓存判定）。
  ///
  /// - 无缓存 → 需要刷新。
  /// - 设置了 server hash → 缓存 `_versionHash` 与 server hash 不一致才刷新
  ///   （hash 匹配则**始终命中缓存，不再依赖 TTL**）。
  /// - 未设置 server hash → 退化为 [ttl] 过期判定。
  bool _needsRefresh() {
    if (_services == null) return true;
    final serverHash = _serverVersionHash;
    if (serverHash != null) {
      return _versionHash != serverHash;
    }
    return _isExpired();
  }

  /// 缓存是否过期（TTL 判定，仅未设置 server hash 时使用）。
  bool _isExpired() {
    final fetched = _fetchedAt;
    if (fetched == null) return true;
    return DateTime.now().difference(fetched) > ttl;
  }

  /// 静默刷新（hash 变化时的主动刷新，失败静默，后续 getServices 有旧缓存则
  /// 继续用）。返回 future 供 [setServerVersionHash] await。
  Future<void> _refreshQuietly() async {
    try {
      await refresh();
    } on AppException {
      // hash 变化的主动刷新失败：静默，后续 getServices 有旧缓存则继续用。
    }
  }
}
