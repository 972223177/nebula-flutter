/// ApprovalDialog 三按钮 + 风险/预览测试（04-03 / APPROVAL-05）。
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/llm/approval/approval_dialog.dart';
import 'package:nebula_flutter/core/services/llm/approval/approval_manager.dart';
import 'package:nebula_flutter/core/services/llm/core/skill.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';
import 'package:nebula_flutter/core/theme/app_theme.dart';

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
      const SkillCostEstimate(tokens: 100, duration: Duration(seconds: 2));

  @override
  SchemaSchema get inputSchema => const SchemaObject(properties: {});

  @override
  SchemaSchema get outputSchema => const SchemaObject(properties: {});

  @override
  Future<SkillResult> execute(SkillInput input, SkillContext ctx) async =>
      const SkillSuccess({});
}

class _LowRiskSkill extends Skill {
  @override
  String get name => 'LowSkill';

  @override
  String get version => '1.0.0';

  @override
  String get description => '纯本地计算 Skill';

  @override
  SchemaSchema get inputSchema => const SchemaObject(properties: {});

  @override
  SchemaSchema get outputSchema => const SchemaObject(properties: {});

  @override
  Future<SkillResult> execute(SkillInput input, SkillContext ctx) async =>
      const SkillSuccess({});
}

/// 直接挂载 [ApprovalDialog]，点按指定按钮文本后回传 [ApprovalDecision]。
Future<ApprovalDecision> _openAndTap(
  WidgetTester tester,
  Skill skill,
  String buttonText, {
  Map<String, dynamic> input = const {},
}) async {
  late ApprovalDecision result;
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.dark,
      home: Scaffold(
        body: ApprovalDialog(
          call: SkillCall(skill, input),
          onResult: (d) => result = d,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text(buttonText));
  await tester.pumpAndSettle();
  return result;
}

void main() {
  group('ApprovalDialog 三按钮', () {
    testWidgets('拒绝 → ApprovalRejected 且不批准', (tester) async {
      final d = await _openAndTap(tester, _LlmSkill(), '拒绝');
      expect(d, isA<ApprovalRejected>());
      expect(d.approved, isFalse);
    });

    testWidgets('允许一次 → ApprovalApproved(trustForever: false)', (tester) async {
      final d = await _openAndTap(tester, _LlmSkill(), '允许一次');
      expect(d, isA<ApprovalApproved>());
      expect((d as ApprovalApproved).trustForever, isFalse);
    });

    testWidgets('永久信任 → ApprovalApproved(trustForever: true)', (tester) async {
      final d = await _openAndTap(tester, _LlmSkill(), '永久信任');
      expect(d, isA<ApprovalApproved>());
      expect((d as ApprovalApproved).trustForever, isTrue);
    });
  });

  group('ApprovalDialog 风险/预览', () {
    testWidgets('中风险 Skill 展示风险等级警告', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: Scaffold(
            body: ApprovalDialog(
              call: SkillCall(_LlmSkill(), const {}),
              onResult: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('风险等级：中'), findsOneWidget);
    });

    testWidgets('低风险 Skill 不展示风险警告', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: Scaffold(
            body: ApprovalDialog(
              call: SkillCall(_LowRiskSkill(), const {}),
              onResult: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('风险等级：'), findsNothing);
    });

    testWidgets('输入预览截断至 200 字符并加省略号', (tester) async {
      final long = 'x' * 500;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: Scaffold(
            body: ApprovalDialog(
              call: SkillCall(_LlmSkill(), {'text': long}),
              onResult: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final preview = tester
          .widgetList(find.byType(Text))
          .whereType<Text>()
          .where((t) => (t.data ?? '').startsWith('x'))
          .toList();
      expect(preview, isNotEmpty);
      expect(preview.first.data!.length, 201);
      expect(preview.first.data!.endsWith('…'), isTrue);
    });

    testWidgets('IN-04：仅含敏感字段时预览不泄露且显示「(无输入)」', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: Scaffold(
            body: ApprovalDialog(
              call: SkillCall(_LlmSkill(),
                  const {'token': 'sk-secret-123', 'password': 'pw'}),
              onResult: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final previews = tester
          .widgetList(find.byType(Text))
          .whereType<Text>()
          .map((t) => t.data ?? '')
          .toList();
      // 不泄露敏感值。
      expect(previews.any((s) => s.contains('sk-secret-123')), isFalse);
      expect(previews.any((s) => s.contains('pw')), isFalse);
      // 无可读字段 → 显示占位，绝不回退到 args.toString()。
      expect(previews.any((s) => s.contains('(无输入)')), isTrue);
    });

    testWidgets('IN-04：敏感字段与可读字段并存时仅展示可读字段', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: Scaffold(
            body: ApprovalDialog(
              call: SkillCall(
                _LlmSkill(),
                const {
                  'text': '请把这封邮件发出',
                  'token': 'sk-secret-123',
                },
              ),
              onResult: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final previews = tester
          .widgetList(find.byType(Text))
          .whereType<Text>()
          .map((t) => t.data ?? '')
          .toList();
      expect(previews.any((s) => s.contains('sk-secret-123')), isFalse,
          reason: '敏感字段不应出现在预览');
      expect(previews.any((s) => s.contains('请把这封邮件发出')), isTrue,
          reason: '可读业务文案应展示');
    });
  });
}
