import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'approval_preferences_notifier.dart';
import 'package:nebula_flutter/core/services/llm/core/skill.dart';

/// 审批决策（sealed）。
///
/// 初版仅两态：[ApprovalApproved] / [ApprovalRejected]。[approved] 为唯一判定
/// 入口。Phase 4 已为 [ApprovalApproved] 扩展 `trustForever` 字段（默认 false，
/// 向后兼容 Phase 1b 无参 `const ApprovalApproved()` 调用点），不改 [request]
/// 签名（接口稳定性保证）。
sealed class ApprovalDecision {
  const ApprovalDecision();

  /// 是否允许执行 Skill。
  bool get approved;

  /// 是否永久信任（跳过后续同类请求审批）。
  ///
  /// 默认 false（本次信任）；[ApprovalApproved] 可经构造参数置 true。
  bool get trustForever => false;
}

/// 用户允许（本次或永久）。
///
/// [trustForever] 默认 false 向后兼容 Phase 1b 无参 `const ApprovalApproved()`
/// 调用点；置 true 时表示用户选择永久信任该 Skill（Phase 4 信任回写使用）。
final class ApprovalApproved extends ApprovalDecision {
  @override
  final bool trustForever;

  const ApprovalApproved({this.trustForever = false});

  @override
  bool get approved => true;
}

/// 用户拒绝（不调用 Skill）。
final class ApprovalRejected extends ApprovalDecision {
  const ApprovalRejected();

  @override
  bool get approved => false;
}

/// 一次审批请求（包装 Skill + 输入）。
final class SkillCall {
  final Skill skill;
  final Map<String, dynamic> input;

  const SkillCall(this.skill, this.input);
}

/// 无 Flutter 依赖的弹窗桥接（UI 层注入，经 `globalNavigatorKeyProvider`
/// 弹 [ApprovalDialog] 并回传 [ApprovalDecision]）。
typedef ApprovalDialogHandler = Future<ApprovalDecision> Function(SkillCall call);

/// 审批管理器（Phase 1b 最小实现，三层逻辑；Phase 4 接 Preferences 持久化）。
///
/// 三层决策：Layer1 全局信任 → Layer2 per-skill 信任（读 [approvalPreferencesProvider]）
/// → Layer3 非 LLM 免审 / 涉 LLM 弹窗。[ref] 可选（测试可不传），非空时 Layer2
/// 与 trustForever 回写生效。
class ApprovalManager {
  /// Riverpod [Ref]，用于读取/回写 [approvalPreferencesProvider]。
  ///
  /// 可为 null（向后兼容不传 ref 的纯单测）；null 时 Layer2 与信任回写跳过。
  final Ref? ref;

  /// Layer 1：全局信任模式。`true` 时所有请求直接放行（不弹窗）。
  final bool trustAll;

  /// UI 层注入的弹窗桥接（Layer 3 涉 LLM Skill 触发）。
  ///
  /// 非 final：UI 层（Notifier build 阶段）经 `globalNavigatorKeyProvider`
  /// 注入；构造时可不传，运行期再赋值。
  ApprovalDialogHandler? dialogHandler;

  final Map<String, ApprovalDecision> _cache = {};

  ApprovalManager({this.ref, this.trustAll = false, this.dialogHandler});

  /// 请求审批。三层逻辑：
  ///
  /// 1. 已缓存（永久信任）→ 直接返回；
  /// 2. [trustAll] → [ApprovalApproved]；
  /// 3. Layer2：per-skill 信任命中（[approvalPreferencesProvider.trustedSkills]）→
  ///    [ApprovalApproved]；
  /// 4. [Skill.requiresApproval] == false → [ApprovalApproved]（低风险纯计算 Skill 免审）；
  /// 5. 需审批且未信任 → 弹窗（[dialogHandler]），无 handler 视为拒绝。
  Future<ApprovalDecision> request(SkillCall call) async {
    final cached = _cache[call.skill.id];
    if (cached != null) return cached;

    // Layer 1：全局信任模式。
    if (trustAll) return const ApprovalApproved();

    // Layer 2：per-skill 信任（读本地持久化偏好）。
    if (ref != null &&
        ref!.read(approvalPreferencesProvider).trustedSkills.contains(call.skill.id)) {
      return const ApprovalApproved();
    }

    // Layer 3：无需审批的 Skill 自动放行（低风险纯计算，如 SearchHistorySkill）。
    if (!call.skill.requiresApproval) return const ApprovalApproved();

    // 需审批且未信任 → 弹窗；无 handler 视为拒绝。
    final decision = await dialogHandler?.call(call) ?? const ApprovalRejected();
    if (decision is ApprovalApproved && decision.trustForever && ref != null) {
      // 用户选择永久信任 → 回写偏好，后续同 Skill 走 Layer2 自动通过。
      ref!.read(approvalPreferencesProvider.notifier).trustSkill(call.skill.id);
    }
    // 仅「永久信任」进内存缓存；「允许一次」每次重新弹窗（WR-01 修复：
    // 旧逻辑对 approved 一律缓存，使「允许一次」退化为永久免审）。
    if (decision is ApprovalApproved && decision.trustForever) {
      _cache[call.skill.id] = decision;
    }
    return decision;
  }

  /// 清除「允许一次」缓存（登录态切换 / 测试重置用）。
  void clearCache() => _cache.clear();
}
