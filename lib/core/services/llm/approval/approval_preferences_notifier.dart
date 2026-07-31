import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nebula_flutter/core/utils/providers.dart'
    show sharedPreferencesProvider;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:nebula_flutter/core/services/llm/approval/approval_preferences.dart';

/// Approval 偏好 Notifier（全局 SSOT，APPROVAL-04）。
///
/// 封装 [ApprovalPreferences] 的 SharedPreferences 读写，是 Manager 的 Layer 2
/// per-skill 信任与 `AISkillsSettingsPage` 的数据来源。state 即 [ApprovalPreferences]
/// 本身（纯数据，无中间态，不涉及 Drift SSOT——偏好走 SharedPreferences）。
class ApprovalPreferencesNotifier extends Notifier<ApprovalPreferences> {
  SharedPreferences get _prefs => ref.read(sharedPreferencesProvider);

  @override
  ApprovalPreferences build() {
    final raw = _prefs.getString(kApprovalPrefsKey);
    if (raw == null || raw.isEmpty) return const ApprovalPreferences();
    try {
      return ApprovalPreferences.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      // 存储损坏时回退默认，不抛（避免 UI 崩溃）。
      return const ApprovalPreferences();
    }
  }

  /// 设置全局审批模式并落盘。
  void setGlobalMode(ApprovalGlobalMode mode) {
    state = state.copyWith(globalMode: mode);
    _persist();
  }

  /// 永久信任某 Skill 并落盘。
  void trustSkill(String name) {
    state = state.copyWith(trustedSkills: {...state.trustedSkills, name});
    _persist();
  }

  /// 取消某 Skill 的永久信任并落盘。
  void untrustSkill(String name) {
    state = state.copyWith(
      trustedSkills: {...state.trustedSkills}..remove(name),
    );
    _persist();
  }

  /// 记录某 Skill 被拒绝（含时间）并落盘。
  void recordRejection(String name) {
    state = state.copyWith(
      recentlyRejected: {...state.recentlyRejected, name: DateTime.now()},
    );
    _persist();
  }

  /// 状态先更新（不阻塞 UI），落盘异常吞掉不向上抛（沙盒/权限问题不致 UI 崩溃）。
  void _persist() {
    try {
      _prefs.setString(kApprovalPrefsKey, jsonEncode(state.toJson()));
    } catch (_) {
      // 存储失败仅吞掉，不阻断 UI 交互。
    }
  }
}

/// Approval 偏好 Provider（全局共享，keepAlive）。
final approvalPreferencesProvider =
    NotifierProvider<ApprovalPreferencesNotifier, ApprovalPreferences>(
  ApprovalPreferencesNotifier.new,
);
