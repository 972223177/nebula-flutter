/// Approval 用户偏好（APPROVAL-04 持久化基座）。
///
/// 不可变模型，含全局信任模式 [globalMode]、per-skill 信任集合 [trustedSkills]、
/// 最近拒绝记录 [recentlyRejected]。经 SharedPreferences 序列化（见
/// [approval_preferences_notifier.dart]）。本文件不 import flutter / riverpod，
/// 保持纯 Dart 可独立单测（与 [ApprovalManager] 一致）。
library;

/// 全局审批模式。
enum ApprovalGlobalMode {
  /// 每次涉及 LLM 的 Skill 执行前都询问用户（默认）。
  alwaysAsk,

  /// 信任全部 Skill，跳过弹窗。
  trustAll,
}

/// Approval 用户偏好（纯数据，不可变）。
final class ApprovalPreferences {
  /// 全局审批模式（默认 [ApprovalGlobalMode.alwaysAsk]）。
  final ApprovalGlobalMode globalMode;

  /// 已永久信任的 Skill 名集合（Layer 2 per-skill 信任）。
  final Set<String> trustedSkills;

  /// 最近拒绝的 Skill 名及其拒绝时间（用于展示「最近拒绝」）。
  final Map<String, DateTime> recentlyRejected;

  const ApprovalPreferences({
    this.globalMode = ApprovalGlobalMode.alwaysAsk,
    this.trustedSkills = const {},
    this.recentlyRejected = const {},
  });

  /// 返回 state 不可变副本（便于 Notifier 改 state 后重建）。
  ApprovalPreferences copyWith({
    ApprovalGlobalMode? globalMode,
    Set<String>? trustedSkills,
    Map<String, DateTime>? recentlyRejected,
  }) =>
      ApprovalPreferences(
        globalMode: globalMode ?? this.globalMode,
        trustedSkills: trustedSkills ?? this.trustedSkills,
        recentlyRejected: recentlyRejected ?? this.recentlyRejected,
      );

  /// 序列化为 JSON（SharedPreferences 持久化用）。
  Map<String, dynamic> toJson() => {
        'globalMode': globalMode.name,
        'trustedSkills': trustedSkills.toList(),
        'recentlyRejected':
            recentlyRejected.map((k, v) => MapEntry(k, v.toIso8601String())),
      };

  /// 从 JSON 容错反序列化（缺字段/非法值回退默认，不抛）。
  factory ApprovalPreferences.fromJson(Map<String, dynamic> json) {
    final globalMode = () {
      final raw = json['globalMode'];
      if (raw is String) {
        for (final m in ApprovalGlobalMode.values) {
          if (m.name == raw) return m;
        }
      }
      return ApprovalGlobalMode.alwaysAsk;
    }();

    final trustedSkills = () {
      final raw = json['trustedSkills'];
      if (raw is List) {
        return raw.whereType<String>().toSet();
      }
      return const <String>{};
    }();

    final recentlyRejected = () {
      final raw = json['recentlyRejected'];
      if (raw is Map) {
        final map = <String, DateTime>{};
        for (final entry in raw.entries) {
          if (entry.key is! String || entry.value is! String) continue;
          final dt = DateTime.tryParse(entry.value as String);
          if (dt != null) map[entry.key as String] = dt;
        }
        return map;
      }
      return const <String, DateTime>{};
    }();

    return ApprovalPreferences(
      globalMode: globalMode,
      trustedSkills: trustedSkills,
      recentlyRejected: recentlyRejected,
    );
  }
}

/// SharedPreferences 存储键（集中定义，避免散落）。
const String kApprovalPrefsKey = 'approval_preferences';
