import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/llm/approval/approval_manager.dart';
import 'package:nebula_flutter/core/services/llm/core/skill.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';
import 'package:nebula_flutter/features/ai/data/output_filter.dart';
import 'package:nebula_flutter/features/ai/skill/polish_skill.dart';

/// 纯计算 Skill（不触发 LLM），用于验证 Layer 3 自动放行。
class _NoLlmSkill extends Skill {
  @override
  String get name => 'noop';

  @override
  String get version => '1.0.0';

  @override
  String get description => '纯计算测试 Skill';

  @override
  SchemaSchema get inputSchema => const SchemaObject(properties: {});

  @override
  SchemaSchema get outputSchema => const SchemaObject(properties: {});

  @override
  Future<SkillResult> execute(SkillInput input, SkillContext ctx) async =>
      const SkillSuccess({});
}

void main() {
  group('ApprovalManager 三层逻辑', () {
    test('Layer 1 全局 trustAll 直接放行且不弹窗', () async {
      var dialogCalled = false;
      final manager = ApprovalManager(
        trustAll: true,
        dialogHandler: (call) async {
          dialogCalled = true;
          return const ApprovalRejected();
        },
      );
      final decision = await manager.request(SkillCall(PolishSkill(outputFilter: OutputFilter()), {}));
      expect(decision, isA<ApprovalApproved>());
      expect(decision.approved, isTrue);
      expect(dialogCalled, isFalse, reason: 'trustAll 不应触发弹窗');
    });

    test('Layer 3 非 LLM Skill 自动放行且不弹窗', () async {
      var dialogCalled = false;
      final manager = ApprovalManager(
        dialogHandler: (call) async {
          dialogCalled = true;
          return const ApprovalRejected();
        },
      );
      final decision = await manager.request(SkillCall(_NoLlmSkill(), {}));
      expect(decision, isA<ApprovalApproved>());
      expect(dialogCalled, isFalse, reason: '非 LLM Skill 不应触发弹窗');
    });

    test('涉及 LLM 的 Skill 弹窗，拒绝则不批准', () async {
      var dialogCalled = false;
      final manager = ApprovalManager(
        dialogHandler: (call) async {
          dialogCalled = true;
          return const ApprovalRejected();
        },
      );
      final decision = await manager.request(SkillCall(PolishSkill(outputFilter: OutputFilter()), {}));
      expect(dialogCalled, isTrue);
      expect(decision, isA<ApprovalRejected>());
      expect(decision.approved, isFalse);
    });

    test('弹窗允许一次后缓存，二次请求不再弹窗', () async {
      var calls = 0;
      final manager = ApprovalManager(
        dialogHandler: (call) async {
          calls++;
          return const ApprovalApproved();
        },
      );
      final skill = PolishSkill(outputFilter: OutputFilter());
      final first = await manager.request(SkillCall(skill, {}));
      final second = await manager.request(SkillCall(skill, {}));
      expect(first, isA<ApprovalApproved>());
      expect(second, isA<ApprovalApproved>());
      expect(calls, 1, reason: '允许一次后应走缓存，不再弹窗');
    });

    test('无 dialogHandler 时涉及 LLM Skill 视为拒绝', () async {
      final manager = ApprovalManager();
      final decision = await manager.request(SkillCall(PolishSkill(outputFilter: OutputFilter()), {}));
      expect(decision, isA<ApprovalRejected>());
    });

    test('clearCache 清除允许一次缓存', () async {
      var calls = 0;
      final manager = ApprovalManager(
        dialogHandler: (call) async {
          calls++;
          return const ApprovalApproved();
        },
      );
      final skill = PolishSkill(outputFilter: OutputFilter());
      await manager.request(SkillCall(skill, {}));
      manager.clearCache();
      await manager.request(SkillCall(skill, {}));
      expect(calls, 2, reason: 'clearCache 后第二次应重新弹窗');
    });
  });

  group('ApprovalDecision sealed 契约', () {
    test('ApprovalApproved trustForever 默认 false 且向后兼容无参构造', () {
      final approved = const ApprovalApproved();
      expect(approved, isA<ApprovalDecision>());
      expect(approved.approved, isTrue);
      expect(approved.trustForever, isFalse,
          reason: '默认 false 保证 Phase 1b 的 const ApprovalApproved() 调用点零改动');
    });

    test('ApprovalApproved 可构造 trustForever: true', () {
      const approved = ApprovalApproved(trustForever: true);
      expect(approved.approved, isTrue);
      expect(approved.trustForever, isTrue);
    });

    test('ApprovalRejected.trustForever 恒为 false', () {
      const rejected = ApprovalRejected();
      expect(rejected.trustForever, isFalse);
    });

    test('ApprovalRejected 为不可批准', () {
      const rejected = ApprovalRejected();
      expect(rejected.approved, isFalse);
    });
  });
}
