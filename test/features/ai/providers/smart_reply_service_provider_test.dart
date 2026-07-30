import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/llm/approval/approval_manager.dart';
import 'package:nebula_flutter/core/services/llm/approval/approval_preferences.dart';
import 'package:nebula_flutter/core/services/llm/approval/approval_preferences_notifier.dart';
import 'package:nebula_flutter/features/ai/data/output_filter.dart';
import 'package:nebula_flutter/features/ai/providers/smart_reply_service_provider.dart';
import 'package:nebula_flutter/features/ai/skill/polish_skill.dart';

/// [approvalManagerProvider] 的 [WR-01] 接线测试：验证全局「信任全部」开关经
/// [approvalPreferencesProvider.globalMode] 正确传入 [ApprovalManager.trustAll]，
/// 使设置页开关在运行期审批流程中真正生效（此前该分支无自动化覆盖）。
///
/// 用 fake Notifier 覆写 [approvalPreferencesProvider.build] 返回受控偏好，避免
/// 触碰 [sharedPreferencesProvider]（wiring 验证不需要真实落盘）。
class _FakePrefsNotifier extends ApprovalPreferencesNotifier {
  final ApprovalPreferences _fixed;

  _FakePrefsNotifier(this._fixed);

  @override
  ApprovalPreferences build() => _fixed;
}

void main() {
  group('approvalManagerProvider trustAll 接线（WR-01）', () {
    test('globalMode=trustAll → Manager.trustAll 为 true', () {
      final container = ProviderContainer(overrides: [
        approvalPreferencesProvider.overrideWith(
          () => _FakePrefsNotifier(
            const ApprovalPreferences(globalMode: ApprovalGlobalMode.trustAll),
          ),
        ),
      ]);
      addTearDown(container.dispose);

      final manager = container.read(approvalManagerProvider);

      expect(manager.trustAll, isTrue,
          reason: 'globalMode=trustAll 应经 Provider 接线置 trustAll=true');
    });

    test('globalMode=alwaysAsk → Manager.trustAll 为 false', () {
      final container = ProviderContainer(overrides: [
        approvalPreferencesProvider.overrideWith(
          () => _FakePrefsNotifier(
            const ApprovalPreferences(globalMode: ApprovalGlobalMode.alwaysAsk),
          ),
        ),
      ]);
      addTearDown(container.dispose);

      final manager = container.read(approvalManagerProvider);

      expect(manager.trustAll, isFalse,
          reason: 'globalMode=alwaysAsk 应经 Provider 接线置 trustAll=false');
    });

    test('trustAll 经 Provider 生效：高风控 Skill 免弹窗直接放行', () async {
      final container = ProviderContainer(overrides: [
        approvalPreferencesProvider.overrideWith(
          () => _FakePrefsNotifier(
            const ApprovalPreferences(globalMode: ApprovalGlobalMode.trustAll),
          ),
        ),
      ]);
      addTearDown(container.dispose);

      final manager = container.read(approvalManagerProvider);
      var dialogCalled = false;
      manager.dialogHandler = (call) async {
        dialogCalled = true;
        return const ApprovalRejected();
      };

      final decision = await manager.request(
        SkillCall(PolishSkill(outputFilter: OutputFilter()), {}),
      );

      expect(decision.approved, isTrue,
          reason: 'trustAll 经 Provider 接线应使高风控 Skill 免审放行');
      expect(dialogCalled, isFalse,
          reason: 'trustAll 模式下不应触发审批弹窗');
    });
  });
}
