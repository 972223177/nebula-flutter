import 'dart:async';

import 'package:nebula_flutter/core/services/llm/model_info.dart';
import 'package:nebula_flutter/core/services/llm/model_manager.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_model_controller.dart';

/// 本地模型资源管理器（RUNTIME-02）。
///
/// 在 [LlmModelController]（[ModelManager] 实现）之上封装「槽位互斥 + 幂等
/// 复用 + 闲置超时卸载」策略，供 Skill/Agent 按需加载 chat/embedding 模型。
///
/// 设计要点：
/// - **槽位互斥**：chat 与 embedding 同一时刻仅一个驻留（弱模型内存受限，
///   双槽同时驻留由 [ModelManager] 双通道支持，但 Phase 1a 约定单槽独占以省
///   内存；切换前先 `_unloadCurrent()` 再加载新槽）。
///   ⚠️ 此互斥是 Phase 1a 的 **资源管理策略**，不改动 [ModelManager] 双槽独立
///   计数的底层语义（其注释仍称「双槽可同时驻留」，两者分层不冲突）。
/// - **幂等复用**：同槽已加载且就绪则 `_touch()` 刷新闲置计时，不重复 load。
/// - **闲置超时**：最后一次使用后超 [_idleTimeout] 自动卸载（默认 5 分钟，
///   可构造注入极小值便于测试）。
///
/// [ModelSlot] 无 `none` 成员，故 `_activeSlot` 用 [ModelSlot?]（null = 无槽位）。
///
/// 本文件为纯 Dart，**不 import package:flutter**（Timer 来自 dart:async）。
class LocalLlmResourceManager {
  final LlmModelController _controller;

  /// 闲置超时（默认 5 分钟；测试可注入极小 [Duration] 触发卸载）。
  final Duration _idleTimeout;

  /// 当前激活槽位（null = 无模型驻留）。
  ModelSlot? _activeSlot;

  /// 最后一次使用时间（用于闲置判定）。
  DateTime? _lastUsedAt;

  /// 闲置卸载定时器。
  Timer? _idleTimer;

  /// 缓存当前加载的 chat/embedding 模型，使幂等复用无需重新指定 model。
  ModelInfo? _chatModel;
  ModelInfo? _embedModel;

  /// 构造注入控制器与可选闲置超时（默认 5 分钟）。
  LocalLlmResourceManager(
    this._controller, {
    this._idleTimeout = const Duration(minutes: 5),
  })  : _chatModel = null,
       _embedModel = null;

  /// 当前是否已加载 chat 槽并就绪（供上层跳过重复加载判断，如 Provider 的
  /// `_runGenerate` 在调用 [ensureChatLoaded] 前先据此短路）。
  bool get isChatLoaded => _activeSlot == ModelSlot.chat && _controller.isReady;

  /// 当前是否已加载 embedding 槽并就绪（对称 getter，供 Skill 在复用 embedding
  /// 前判断，避免无谓的 [ensureEmbeddingLoaded] 调用）。
  bool get isEmbeddingLoaded =>
      _activeSlot == ModelSlot.embedding && _controller.isReady;

  /// 确保 chat 槽模型已加载并复用幂等。
  ///
  /// 若当前已为 chat 且就绪 → 仅 [_touch] 刷新计时返回；否则先卸载当前（切换
  /// 槽位），再加载 [model]，置激活槽为 chat，刷新计时并安排闲置卸载。
  Future<void> ensureChatLoaded(ModelInfo model) async {
    // 同槽 + 就绪 + 模型同一（id 一致）→ 幂等复用，不重复 load。
    if (_activeSlot == ModelSlot.chat &&
        _controller.isReady &&
        _chatModel?.id == model.id) {
      _touch();
      _scheduleIdleUnload();
      return;
    }
    await _unloadCurrent();
    await _controller.load(model, slot: ModelSlot.chat);
    _chatModel = model;
    _activeSlot = ModelSlot.chat;
    _touch();
    _scheduleIdleUnload();
  }

  /// 确保 embedding 槽模型已加载（同构用 [ModelSlot.embedding]）。
  Future<void> ensureEmbeddingLoaded(ModelInfo model) async {
    if (_activeSlot == ModelSlot.embedding &&
        _controller.isReady &&
        _embedModel?.id == model.id) {
      _touch();
      _scheduleIdleUnload();
      return;
    }
    await _unloadCurrent();
    await _controller.load(model, slot: ModelSlot.embedding);
    _embedModel = model;
    _activeSlot = ModelSlot.embedding;
    _touch();
    _scheduleIdleUnload();
  }

  /// 仅当当前为 embedding 槽位时释放（chat 槽不误卸）。
  void releaseEmbedding() {
    if (_activeSlot == ModelSlot.embedding) {
      _controller.unloadSlot(ModelSlot.embedding);
      _embedModel = null;
      _activeSlot = null;
      _cancelIdle();
    }
  }

  /// 安排闲置卸载（重置定时器，超时后若仍闲置则卸载）。
  void _scheduleIdleUnload() {
    _idleTimer?.cancel();
    _idleTimer = Timer(_idleTimeout, () {
      if (_isIdle()) _unloadCurrent();
    });
  }

  /// 卸载当前激活槽位（null 时为空操作）。
  Future<void> _unloadCurrent() async {
    if (_activeSlot != null) {
      _controller.unloadSlot(_activeSlot!);
      if (_activeSlot == ModelSlot.chat) _chatModel = null;
      if (_activeSlot == ModelSlot.embedding) _embedModel = null;
      _activeSlot = null;
    }
    _cancelIdle();
  }

  /// 刷新最后使用时间（重置闲置判定基准）。
  void _touch() {
    _lastUsedAt = DateTime.now();
  }

  /// 是否闲置：从未使用或距上次使用 ≥ [_idleTimeout]。
  bool _isIdle() {
    final last = _lastUsedAt;
    if (last == null) return true;
    return DateTime.now().difference(last) >= _idleTimeout;
  }

  /// 取消闲置定时器。
  void _cancelIdle() {
    _idleTimer?.cancel();
    _idleTimer = null;
  }

  /// 释放资源（调用方 onDispose 时调用）：取消定时器并卸载当前模型。
  Future<void> dispose() async {
    _cancelIdle();
    await _unloadCurrent();
  }
}
