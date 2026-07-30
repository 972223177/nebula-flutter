import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/llm/core/skill.dart';
import 'package:nebula_flutter/core/services/llm/core/skill_metadata.dart';
import 'package:nebula_flutter/core/services/llm/core/skill_registry.dart';
import 'package:nebula_flutter/core/services/llm/core/skill_sdk.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';

/// 测试用最小 Skill 实现（无外部依赖，仅满足元数据契约）。
class _TestSkill extends Skill {
  @override
  String get id => 'test';

  @override
  String get name => 'test';

  @override
  String get version => '1.0.0';

  @override
  String get description => 'test skill';

  @override
  bool get involvesLLM => false;

  @override
  SkillRiskLevel get riskLevel => SkillRiskLevel.low;

  @override
  SkillCostEstimate get costEstimate => const SkillCostEstimate(
    tokens: 1,
    duration: Duration(seconds: 1),
    level: SkillCostLevel.trivial,
  );

  @override
  SchemaSchema get inputSchema => const SchemaObject(
    properties: <String, SchemaField>{
      'q': SchemaField(SchemaString(), required: true, description: 'query'),
    },
    required: ['q'],
  );

  @override
  SchemaSchema get outputSchema => const SchemaObject(
    properties: <String, SchemaField>{'r': SchemaField(SchemaString())},
  );

  @override
  List<String> get dependencies => const ['a'];

  @override
  Future<SkillResult> execute(SkillInput input, SkillContext ctx) async =>
      const SkillSuccess(<String, dynamic>{'r': 'ok'});
}

void main() {
  group('SkillRegistrySdk', () {
    late SkillRegistry registry;

    setUp(() {
      registry = InMemorySkillRegistry()..register(_TestSkill());
    });

    test('describeAllMetadata 返回富元数据', () {
      final all = registry.describeAllMetadata();
      expect(all, hasLength(1));
      expect(all.first.name, 'test');
      expect(all.first.riskLevel, SkillRiskLevel.low);
      expect(all.first.dependencies, contains('a'));
    });

    test('describe 按名查；不存在返回 null', () {
      expect(registry.describe('test'), isNotNull);
      expect(registry.describe('nope'), isNull);
    });

    test('discover 按 involvesLLM 过滤', () {
      expect(registry.discover(involvesLLM: false), contains('test'));
      expect(registry.discover(involvesLLM: true), isEmpty);
    });

    test('discover 按 minRisk 过滤', () {
      // test 为 low，medium 不应包含。
      expect(registry.discover(minRisk: SkillRiskLevel.medium), isEmpty);
      expect(registry.discover(minRisk: SkillRiskLevel.low), contains('test'));
    });

    test('discover 组合 involvesLLM + minRisk 过滤', () {
      // `_TestSkill` 为 low 风险且无 LLM。
      expect(
        registry.discover(involvesLLM: false, minRisk: SkillRiskLevel.low),
        contains('test'),
      );
      expect(
        registry.discover(involvesLLM: true, minRisk: SkillRiskLevel.low),
        isEmpty,
      );
    });

    test('describeAllAsJson 结构', () {
      final json = registry.describeAllAsJson();
      expect(json['skills'], isA<List>());
      expect((json['skills'] as List).length, 1);
    });
  });

  group('SkillMetadata 序列化', () {
    test('fromSkill → toJson → fromJson 往返', () {
      final meta = SkillMetadata.fromSkill(_TestSkill());
      final json = meta.toJson();
      expect(json['name'], 'test');
      expect(json['riskLevel'], 'low');
      final back = SkillMetadata.fromJson(json);
      expect(back.name, 'test');
      expect(back.riskLevel, SkillRiskLevel.low);
      expect(back.costEstimate.tokens, 1);
      expect(back.costEstimate.level, SkillCostLevel.trivial);
      expect(back.inputSchema, isA<SchemaObject>());
      expect(back.outputSchema, isA<SchemaObject>());
    });
  });
}
