/// AISkillsSettingsPage widget 测试（APPROVAL-06）。
///
/// override sharedPreferencesProvider（Fake）+ skillRegistryProvider（含多 Skill），
/// 验证全局模式切换写盘、per-skill 信任/取消信任、非 LLM 标记、风险标记。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/llm/approval/approval_preferences.dart';
import 'package:nebula_flutter/core/services/llm/approval/approval_preferences_notifier.dart';
import 'package:nebula_flutter/core/services/llm/core/skill.dart';
import 'package:nebula_flutter/core/services/llm/core/skill_registry.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';
import 'package:nebula_flutter/core/theme/app_theme.dart';
import 'package:nebula_flutter/core/utils/providers.dart' show sharedPreferencesProvider;
import 'package:nebula_flutter/features/ai/providers/smart_reply_service_provider.dart';
import 'package:nebula_flutter/features/settings/ui/ai_skills_settings_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 内存版 SharedPreferences Fake。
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

/// 测试用纯计算 Skill（不触发 LLM，riskLevel low）。
class _NoLlmSkill extends Skill {
  @override
  String get name => 'NoLlmSkill';

  @override
  String get version => '1.0.0';

  @override
  String get description => '本地纯计算 Skill';

  @override
  SchemaSchema get inputSchema => const SchemaObject(properties: {});

  @override
  SchemaSchema get outputSchema => const SchemaObject(properties: {});

  @override
  Future<SkillResult> execute(SkillInput input, SkillContext ctx) async =>
      const SkillSuccess({});
}

/// 测试用中风险 Skill（触发 LLM，medium）。
class _LlmSkill extends Skill {
  @override
  String get name => 'LlmSkill';

  @override
  String get version => '1.0.0';

  @override
  String get description => '含端侧模型生成的 Skill';

  @override
  bool get involvesLLM => true;

  @override
  SkillRiskLevel get riskLevel => SkillRiskLevel.medium;

  @override
  SkillCostEstimate get costEstimate =>
      const SkillCostEstimate(tokens: 256, duration: Duration(seconds: 3));

  @override
  SchemaSchema get inputSchema => const SchemaObject(properties: {});

  @override
  SchemaSchema get outputSchema => const SchemaObject(properties: {});

  @override
  Future<SkillResult> execute(SkillInput input, SkillContext ctx) async =>
      const SkillSuccess({});
}

ProviderContainer _container() {
  final registry = InMemorySkillRegistry()
    ..register(_NoLlmSkill())
    ..register(_LlmSkill());
  return ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(_FakePrefs()),
      skillRegistryProvider.overrideWithValue(registry),
    ],
  );
}

Future<void> _pump(WidgetTester tester, ProviderContainer container) async {
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: AppTheme.dark,
        home: const AISkillsSettingsPage(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('AISkillsSettingsPage', () {
    testWidgets('展示所有注册 Skill（含非 LLM 标记与风险标记）', (tester) async {
      final c = _container();
      await _pump(tester, c);
      expect(find.text('NoLlmSkill v1.0.0'), findsOneWidget);
      expect(find.text('LlmSkill v1.0.0'), findsOneWidget);
      expect(find.textContaining('不调用 LLM'), findsOneWidget);
      expect(find.textContaining('风险等级：中'), findsOneWidget);
      c.dispose();
    });

    testWidgets('全局模式切换写 approvalPreferencesProvider 并持久化', (tester) async {
      final c = _container();
      await _pump(tester, c);
      // 默认 alwaysAsk。
      expect(
        c.read(approvalPreferencesProvider).globalMode,
        ApprovalGlobalMode.alwaysAsk,
      );
      await tester.tap(find.text('完全信任所有'));
      await tester.pumpAndSettle();
      expect(
        c.read(approvalPreferencesProvider).globalMode,
        ApprovalGlobalMode.trustAll,
      );
      c.dispose();
    });

    testWidgets('点「永久信任」加入 trustedSkills；点「取消信任」移除', (tester) async {
      final c = _container();
      await _pump(tester, c);
      // LlmSkill 默认「需询问」显示「永久信任」按钮（按 Key 精确命中）。
      final trustFinder = find.byKey(const Key('trust-LlmSkill'));
      expect(trustFinder, findsOneWidget);
      await tester.ensureVisible(trustFinder);
      await tester.pumpAndSettle();
      await tester.tap(trustFinder);
      await tester.pumpAndSettle();
      expect(
        c.read(approvalPreferencesProvider).trustedSkills,
        contains('LlmSkill'),
      );
      // 此时显示「取消信任」。
      final untrustFinder = find.byKey(const Key('untrust-LlmSkill'));
      expect(untrustFinder, findsOneWidget);
      await tester.ensureVisible(untrustFinder);
      await tester.pumpAndSettle();
      await tester.tap(untrustFinder);
      await tester.pumpAndSettle();
      expect(
        c.read(approvalPreferencesProvider).trustedSkills,
        isNot(contains('LlmSkill')),
      );
      c.dispose();
    });

    testWidgets('全局 trustAll 时隐藏信任操作按钮', (tester) async {
      final c = _container();
      await _pump(tester, c);
      await tester.tap(find.text('完全信任所有'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextButton, '永久信任'), findsNothing);
      expect(find.widgetWithText(TextButton, '取消信任'), findsNothing);
      c.dispose();
    });

    testWidgets('trustAll 下已单独信任 Skill 显示「已信任（自动通过）」，未信任显示「自动通过」', (tester) async {
      final c = _container();
      await _pump(tester, c);
      // 先永久信任 LlmSkill（alwaysAsk 下）。
      final trustFinder = find.byKey(const Key('trust-LlmSkill'));
      await tester.ensureVisible(trustFinder);
      await tester.pumpAndSettle();
      await tester.tap(trustFinder);
      await tester.pumpAndSettle();
      // 断言 alwaysAsk 下已显示「已信任」。
      expect(find.text('状态：已信任'), findsOneWidget);
      // 切到全局 trustAll。
      await tester.tap(find.text('完全信任所有'));
      await tester.pumpAndSettle();
      // 已单独信任的 LlmSkill 保留信任信息；未单独信任的 NoLlmSkill 仅「自动通过」。
      expect(find.text('状态：已信任（自动通过）'), findsOneWidget);
      expect(find.text('状态：自动通过'), findsOneWidget);
      c.dispose();
    });
  });
}
