import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nebula_flutter/core/services/llm/provider/default_model_selector.dart';
import 'package:nebula_flutter/core/utils/providers.dart'
    show sharedPreferencesProvider;
import 'package:shared_preferences/shared_preferences.dart';

/// 默认模型选择 Notifier（全局 SSOT，CLOUD-06）。
///
/// 封装 [DefaultModelSelector] 的 SharedPreferences 读写（偏好走
/// SharedPreferences，非 Drift SSOT）。state 即 [DefaultModelSelector] 本身。
class DefaultModelSelectorNotifier extends Notifier<DefaultModelSelector> {
  SharedPreferences get _prefs => ref.read(sharedPreferencesProvider);

  @override
  DefaultModelSelector build() {
    final raw = _prefs.getString(kDefaultModelSelectorKey);
    if (raw == null || raw.isEmpty) return const DefaultModelSelector();
    try {
      return DefaultModelSelector.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      // 存储损坏时回退默认，不抛（避免 UI 崩溃）。
      return const DefaultModelSelector();
    }
  }

  /// 设置选择模式（本地 / 指定云 / 自适应）并落盘。
  ///
  /// 切到 [ModelSelectionMode.localOnly] 时顺带清除云端目标
  /// （`cloudProviderId`/`cloudModelName`）——本地模式不需要云端目标，且避免
  /// 残留悬挂引用导致 `_buildCloudRuntime` 构造占位 cloud（断链 C 修复，
  /// 2026-08-11）。
  void setMode(ModelSelectionMode mode) {
    state = (mode == ModelSelectionMode.localOnly)
        ? state.copyWith(
            mode: mode,
            cloudProviderId: null,
            cloudModelName: null,
          )
        : state.copyWith(mode: mode);
    _persist();
  }

  /// 清除云端目标（`cloudProviderId`/`cloudModelName`）并回落到
  /// [ModelSelectionMode.localOnly]。供删除默认 Provider 时彻底清除悬挂引用。
  void clearCloudTarget() {
    state = const DefaultModelSelector();
    _persist();
  }

  /// 设置指定云端 Provider + 模型（`specificCloud` 模式用）并落盘。
  void setCloudTarget(String providerId, String modelName) {
    state = state.copyWith(
      mode: ModelSelectionMode.specificCloud,
      cloudProviderId: providerId,
      cloudModelName: modelName,
    );
    _persist();
  }

  /// 状态先更新（不阻塞 UI），落盘异常仅告警不向上抛（不致 UI 崩溃）。
  ///
  /// IN-03：失败时 `debugPrint` 记录，避免用户偏好静默丢失无法诊断。
  void _persist() {
    try {
      _prefs.setString(kDefaultModelSelectorKey, jsonEncode(state.toJson()));
    } catch (e) {
      // 存储失败仅告警记录，不阻断 UI 交互。
      debugPrint('DefaultModelSelector 持久化失败: $e');
    }
  }
}

/// 默认模型选择 Provider（全局共享，keepAlive）。
final defaultModelSelectorProvider =
    NotifierProvider<DefaultModelSelectorNotifier, DefaultModelSelector>(
  DefaultModelSelectorNotifier.new,
);
