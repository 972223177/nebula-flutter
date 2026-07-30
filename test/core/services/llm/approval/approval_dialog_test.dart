/// ApprovalDialog 三按钮 + 风险/成本/预览 widget 测试（APPROVAL-05）。
///
/// 手动 Fake Skill + 捕获式 onResult。验证：拒绝/允许一次/永久信任三按钮分别 pop
/// 对应 ApprovalDecision；中风险 Skill 显示风险警告；超长/非 text 输入预览截断。
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/llm/approval/approval_dialog.dart';
import 'package:nebula_flutter/core/services/llm/approval/approval_manager.dart';
import 'package:nebula_flutter/core/services/llm/core/skill.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';

/// 可控风险的 Fake Skill（成本默认可覆盖）。
class _FakeSkill extends Skill {
  @override
  final SkillRiskLevel riskLevel;

  @override
  SkillCostEstimate costEstimate;

  _FakeSkill([
    this.riskLevel = SkillRiskLevel.low,
    this.costEstimate = SkillCostEstimate.zero,
  ]);

  @override
  String get name => 'FakeSkill';

  @override
  String get version => '1.0.0';

  @override
  String get description => '测试 Skill';

  @override
  SchemaSchema get inputSchema => const SchemaObject(properties: {});

  @override
  SchemaSchema get outputSchema => const SchemaObject(properties: {});

  @override
  Future<SkillResult> execute(SkillInput input, SkillContext ctx) async =>
      const SkillSuccess({});
}

Future<void> _openDialog(
  WidgetTester tester, {
  required Skill skill,
  required Map<String, dynamic> input,
  required void Function(ApprovalDecision) onResult,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData.light(),
      darkTheme: ThemeData.dark(),
      home: Builder(
        builder: (context) => ElevatedButton(
          onPressed: () async {
            final d = await showDialog<ApprovalDecision>(
              context: context,
              builder: (_) => ApprovalDialog(
                call: SkillCall(skill, input),
                onResult: onResult,
              ),
            );
            if (d != null) onResult(d);
          },
          child: const Text('open'),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  group('ApprovalDialog 三按钮', () {
    testWidgets('拒绝 → pop ApprovalRejected', (tester) async {
      ApprovalDecision? result;
      await _openDialog(
        tester,
        skill: _FakeSkill(SkillRiskLevel.medium),
        input: {'text': 'hi'},
        onResult: (d) => result = d,
      );
      await tester.tap(find.text('拒绝'));
      await tester.pumpAndSettle();
      expect(result, isA<ApprovalRejected>());
    });

    testWidgets('允许一次 → pop ApprovalApproved(trustForever:false)', (tester) async {
      ApprovalDecision? result;
      await _openDialog(
        tester,
        skill: _FakeSkill(SkillRiskLevel.medium),
        input: {'text': 'hi'},
        onResult: (d) => result = d,
      );
      await tester.tap(find.text('允许一次'));
      await tester.pumpAndSettle();
      expect(result, isA<ApprovalApproved>());
      expect((result as ApprovalApproved).trustForever, isFalse);
    });

    testWidgets('永久信任 → pop ApprovalApproved(trustForever:true)', (tester) async {
      ApprovalDecision? result;
      await _openDialog(
        tester,
        skill: _FakeSkill(SkillRiskLevel.medium),
        input: {'text': 'hi'},
        onResult: (d) => result = d,
      );
      await tester.tap(find.text('永久信任'));
      await tester.pumpAndSettle();
      expect(result, isA<ApprovalApproved>());
      expect((result as ApprovalApproved).trustForever, isTrue);
    });
  });

  group('ApprovalDialog 风险/成本/预览', () {
    testWidgets('中风险 Skill 显示风险警告行', (tester) async {
      await _openDialog(
        tester,
        skill: _FakeSkill(SkillRiskLevel.medium),
        input: {'text': 'hi'},
        onResult: (_) {},
      );
      expect(find.text('风险等级：中'), findsOneWidget);
    });

    testWidgets('低风险 Skill 不显示风险警告', (tester) async {
      await _openDialog(
        tester,
        skill: _FakeSkill(SkillRiskLevel.low),
        input: {'text': 'hi'},
        onResult: (_) {},
      );
      expect(find.text('风险等级：低'), findsNothing);
    });

    testWidgets('成本行展示 token 与耗时', (tester) async {
      await _openDialog(
        tester,
        skill: _FakeSkill(
          SkillRiskLevel.low,
          const SkillCostEstimate(tokens: 256, duration: Duration(seconds: 3)),
        ),
        input: {'text': 'hi'},
        onResult: (_) {},
      );
      expect(find.textContaining('256 token'), findsOneWidget);
      expect(find.textContaining('3s'), findsOneWidget);
    });

    testWidgets('非 text 输入预览取首个非空值', (tester) async {
      await _openDialog(
        tester,
        skill: _FakeSkill(SkillRiskLevel.low),
        input: {'topic': '天气', 'text': ''},
        onResult: (_) {},
      );
      // 预览容器展示首个非空值「天气」。
      expect(find.text('天气'), findsWidgets);
    });

    testWidgets('超长输入预览截断至 200 字符', (tester) async {
      final long = 'x' * 500;
      await _openDialog(
        tester,
        skill: _FakeSkill(SkillRiskLevel.low),
        input: {'text': long},
        onResult: (_) {},
      );
      final texts = tester
          .widgetList<Text>(find.byType(Text))
          .map((t) => t.data ?? '')
          .where((s) => s.startsWith('x'))
          .toList();
      expect(texts, isNotEmpty);
      final preview = texts.first;
      expect(preview.length, 201, reason: '200 字符 + 省略号');
      expect(preview.endsWith('…'), isTrue);
    });
  });
}
