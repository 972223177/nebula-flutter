import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/llm/core/skill.dart';
import 'package:nebula_flutter/core/services/llm/core/skill_registry.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';

/// 返回固定值的测试 Skill。
class EchoSkill extends Skill {
  @override
  String get name => 'echo';

  @override
  String get version => '0.1.0';

  @override
  String get description => '回显输入';

  @override
  SchemaSchema get inputSchema =>
      const SchemaObject(properties: {'msg': SchemaField(SchemaEnum(['m']))});

  @override
  SchemaSchema get outputSchema =>
      const SchemaObject(properties: {'out': SchemaField(SchemaEnum(['o']))});

  @override
  Future<SkillResult> execute(SkillInput input, SkillContext ctx) async {
    return SkillSuccess({'out': input.getStringOrNull('msg') ?? ''});
  }
}

void main() {
  late InMemorySkillRegistry registry;

  setUp(() => registry = InMemorySkillRegistry());

  test('register/get/list 正常工作', () {
    final skill = EchoSkill();
    registry.register(skill);
    expect(registry.get('echo'), same(skill));
    expect(registry.list(), contains(skill));
    expect(registry.get('missing'), isNull);
  });

  test('call 经 execute 返回 SkillSuccess 值', () async {
    registry.register(EchoSkill());
    final result = await registry.call<Map<String, dynamic>>(
      'echo',
      {'msg': 'hi'},
    );
    expect(result['out'], 'hi');
  });

  test('call 未注册 Skill 抛 ArgumentError', () async {
    expect(
      () => registry.call('nope', const {}),
      throwsArgumentError,
    );
  });

  test('describeAll 返回 name/version/description/riskLevel 元数据', () {
    registry.register(EchoSkill());
    final all = registry.describeAll();
    expect(all.length, 1);
    expect(all.first['name'], 'echo');
    expect(all.first['version'], '0.1.0');
    expect(all.first['description'], '回显输入');
    expect(all.first['riskLevel'], 'low');
  });
}
