import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nebula_flutter/core/services/llm/approval/approval_manager.dart';
import 'package:nebula_flutter/core/services/llm/approval/approval_preferences_notifier.dart';
import 'package:nebula_flutter/core/utils/providers.dart' show sharedPreferencesProvider;
import 'package:nebula_flutter/core/services/llm/core/skill.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';
import 'package:nebula_flutter/features/ai/data/output_filter.dart';
import 'package:nebula_flutter/features/ai/skill/polish_skill.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 内存版 SharedPreferences Fake（仅实现测试所需方法，其余走 noSuchMethod）。
class _FakePrefs implements SharedPreferences {
  final Map<String, Object> _store = {};

  @override
  Set<String> getKeys() => Set<String>.from(_store.keys);

  @override
  String? getString(String key) => _store[key] as String?;

  @override
  bool? getBool(String key) => _store[key] as bool?;

  @override
  int? getInt(String key) => _store[key] as int?;

  @override
  double? getDouble(String key) => _store[key] as double?;

  @override
  List<String>? getStringList(String key) => _store[key] as List<String>?;

  @override
  bool containsKey(String key) => _store.containsKey(key);

  @override
  Future<bool> setString(String key, String value) async {
    _store[key] = value;
    return true;
  }

  @override
  Future<bool> setBool(String key, bool value) async {
    _store[key] = value;
    return true;
  }

  @override
  Future<bool> setInt(String key, int value) async {
    _store[key] = value;
    return true;
  }

  @override
  Future<bool> setDouble(String key, double value) async {
    _store[key] = value;
    return true;
  }

  @override
  Future<bool> setStringList(String key, List<String> value) async {
    _store[key] = value;
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    _store.remove(key);
    return true;
  }

  @override
  Future<bool> clear() async {
    _store.clear();
    return true;
  }

  @override
  Future<void> reload() async {}

  @override
  Future<bool> commit() async => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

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

/// 高风险纯计算 Skill（不触发 LLM，但 [riskLevel] 高），用于验证
/// 闸门基于 [Skill.requiresApproval] 而非仅 [involvesLLM]（IN-01 回归）。
class _HighRiskNoLlmSkill extends Skill {
  @override
  String get name => 'risky-noop';

  @override
  String get version => '1.0.0';

  @override
  String get description => '高风险纯计算测试 Skill';

  @override
  SkillRiskLevel get riskLevel => SkillRiskLevel.high;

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

    test('高风险纯计算 Skill 经 requiresApproval 闸门弹窗（IN-01 回归）', () async {
      var dialogCalled = false;
      final manager = ApprovalManager(
        dialogHandler: (call) async {
          dialogCalled = true;
          return const ApprovalRejected();
        },
      );
      final decision = await manager.request(SkillCall(_HighRiskNoLlmSkill(), {}));
      expect(dialogCalled, isTrue, reason: '高风险非 LLM Skill 不应被直接放行');
      expect(decision, isA<ApprovalRejected>());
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

    test('弹窗永久信任后缓存，二次请求不再弹窗', () async {
      var calls = 0;
      final manager = ApprovalManager(
        dialogHandler: (call) async {
          calls++;
          return const ApprovalApproved(trustForever: true);
        },
      );
      final skill = PolishSkill(outputFilter: OutputFilter());
      final first = await manager.request(SkillCall(skill, {}));
      final second = await manager.request(SkillCall(skill, {}));
      expect(first, isA<ApprovalApproved>());
      expect(second, isA<ApprovalApproved>());
      expect((second as ApprovalApproved).trustForever, isTrue);
      expect(calls, 1, reason: '永久信任后应走缓存，不再弹窗');
    });

    test('弹窗允许一次不缓存，二次请求重新弹窗', () async {
      var calls = 0;
      final manager = ApprovalManager(
        dialogHandler: (call) async {
          calls++;
          return const ApprovalApproved(); // 允许一次（trustForever 默认 false）
        },
      );
      final skill = PolishSkill(outputFilter: OutputFilter());
      await manager.request(SkillCall(skill, {}));
      await manager.request(SkillCall(skill, {}));
      expect(calls, 2, reason: '允许一次不应进缓存，二次请求重新弹窗');
    });

    test('无 dialogHandler 时涉及 LLM Skill 视为拒绝', () async {
      final manager = ApprovalManager();
      final decision = await manager.request(SkillCall(PolishSkill(outputFilter: OutputFilter()), {}));
      expect(decision, isA<ApprovalRejected>());
    });

    test('clearCache 清除永久信任缓存', () async {
      var calls = 0;
      final manager = ApprovalManager(
        dialogHandler: (call) async {
          calls++;
          return const ApprovalApproved(trustForever: true);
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

  group('ApprovalManager Layer2 + 信任回写（带 Ref）', () {
    late ProviderContainer container;
    late Ref ref;

    setUp(() {
      container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(_FakePrefs())],
      );
      ref = container.read(_exposeRefProvider);
    });

    tearDown(() => container.dispose());

    test('Layer2：trustedSkills 命中 涉 LLM Skill 直接放行且不弹窗', () async {
      final skill = PolishSkill(outputFilter: OutputFilter());
      container.read(approvalPreferencesProvider.notifier).trustSkill(skill.id);
      var dialogCalled = false;
      final manager = ApprovalManager(
        ref: ref,
        dialogHandler: (call) async {
          dialogCalled = true;
          return const ApprovalRejected();
        },
      );
      final decision = await manager.request(SkillCall(skill, {}));
      expect(decision, isA<ApprovalApproved>());
      expect(dialogCalled, isFalse, reason: 'Layer2 命中应跳过弹窗');
    });

    test('弹窗返回 trustForever:true 回写 trustedSkills（后续走 Layer2 自动通过）', () async {
      final skill = PolishSkill(outputFilter: OutputFilter());
      var calls = 0;
      final manager = ApprovalManager(
        ref: ref,
        dialogHandler: (call) async {
          calls++;
          return const ApprovalApproved(trustForever: true);
        },
      );
      final first = await manager.request(SkillCall(skill, {}));
      expect(first, isA<ApprovalApproved>());
      expect((first as ApprovalApproved).trustForever, isTrue);
      // 信任回写已发生。
      expect(
        container.read(approvalPreferencesProvider).trustedSkills,
        contains(skill.id),
      );
      // 二次请求不再弹窗（Layer2 命中）。
      final second = await manager.request(SkillCall(skill, {}));
      expect(second, isA<ApprovalApproved>());
      expect(calls, 1, reason: '信任回写后二次请求应走 Layer2 缓存外放行');
    });

    test('无 Ref 时 Layer2 跳过（向后兼容纯单测）', () async {
      var dialogCalled = false;
      final manager = ApprovalManager(
        dialogHandler: (call) async {
          dialogCalled = true;
          return const ApprovalRejected();
        },
      );
      // 未传 ref，即便 preferences 有 trustedSkills 也不生效（仍弹窗）。
      container.read(approvalPreferencesProvider.notifier).trustSkill('PolishSkill');
      final decision = await manager.request(
        SkillCall(PolishSkill(outputFilter: OutputFilter()), {}),
      );
      expect(dialogCalled, isTrue);
      expect(decision, isA<ApprovalRejected>());
    });

    test('CR-01：永久信任后取消信任，下次请求重新弹窗（缓存与偏好对账）', () async {
      final skill = PolishSkill(outputFilter: OutputFilter());
      var calls = 0;
      final manager = ApprovalManager(
        ref: ref,
        dialogHandler: (call) async {
          calls++;
          return const ApprovalApproved(trustForever: true);
        },
      );
      // 首次：弹窗 → 永久信任 → 回写偏好 + 进缓存。
      await manager.request(SkillCall(skill, {}));
      expect(calls, 1);
      expect(
        container.read(approvalPreferencesProvider).trustedSkills,
        contains(skill.id),
      );
      // 用户在设置页取消信任（仅改 Preferences，Manager 缓存不被清）。
      container.read(approvalPreferencesProvider.notifier).untrustSkill(skill.id);
      expect(
        container.read(approvalPreferencesProvider).trustedSkills,
        isNot(contains(skill.id)),
      );
      // 二次：缓存与偏好对账 → 缓存失效 → 重新弹窗。
      await manager.request(SkillCall(skill, {}));
      expect(calls, 2, reason: 'CR-01 修复后取消信任应使下次请求重新弹窗');
    });

    test('WR-02：拒绝时记录到 recentlyRejected', () async {
      final skill = PolishSkill(outputFilter: OutputFilter());
      final manager = ApprovalManager(
        ref: ref,
        dialogHandler: (call) async => const ApprovalRejected(),
      );
      final decision = await manager.request(SkillCall(skill, {}));
      expect(decision, isA<ApprovalRejected>());
      final recent = container.read(approvalPreferencesProvider).recentlyRejected;
      expect(recent, contains(skill.id), reason: 'WR-02：拒绝应记录 recentlyRejected');
    });
  });

  group('ApprovalManager 并发去重（WR-03）', () {
    test('并发同 Skill 仅弹窗一次', () async {
      var calls = 0;
      final manager = ApprovalManager(
        dialogHandler: (call) async {
          calls++;
          return const ApprovalApproved();
        },
      );
      final skill = PolishSkill(outputFilter: OutputFilter());
      final r1 = manager.request(SkillCall(skill, {}));
      final r2 = manager.request(SkillCall(skill, {}));
      final results = await Future.wait([r1, r2]);
      expect(calls, 1, reason: '并发同 Skill 应去重为一次弹窗');
      expect(results.every((d) => d.approved), isTrue);
    });

    test('并发同 Skill 拒绝仅记录一次 recentlyRejected', () async {
      var calls = 0;
      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(_FakePrefs())],
      );
      final ref = container.read(_exposeRefProvider);
      final manager = ApprovalManager(
        ref: ref,
        dialogHandler: (call) async {
          calls++;
          return const ApprovalRejected();
        },
      );
      final skill = PolishSkill(outputFilter: OutputFilter());
      final r1 = manager.request(SkillCall(skill, {}));
      final r2 = manager.request(SkillCall(skill, {}));
      await Future.wait([r1, r2]);
      expect(calls, 1, reason: '并发拒绝应去重为一次弹窗');
      final recent = container.read(approvalPreferencesProvider).recentlyRejected;
      expect(recent.containsKey(skill.id), isTrue,
          reason: '并发弹窗经去重，仅记录一次拒绝');
      expect(recent.length, 1);
      container.dispose();
    });
  });
}

/// 暴露真实 [Ref] 的临时 Provider（测试用，便于传给 [ApprovalManager.ref]）。
final _exposeRefProvider = Provider<Ref>((ref) => ref);
