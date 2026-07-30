import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_to_grammar.dart';

/// PolishSkill 风格 outputSchema（与 schema_parser_test 对齐）。
SchemaObject get _polishSchema => const SchemaObject(
      properties: {
        'tone': SchemaField(SchemaEnum(['formal', 'casual'])),
        'text': SchemaField(SchemaEnum(['ok']), required: true),
      },
      required: ['text'],
    );

void main() {
  test('SchemaEnum 生成含字面量枚举分支', () {
    const schema = SchemaEnum(['a', 'b', 'c']);
    final g = SchemaToGrammar.toGBNF(schema);
    expect(g, contains('"a"'));
    expect(g, contains('"b"'));
    expect(g, contains('"c"'));
    expect(g, contains('|'));
  });

  test('SchemaObject 生成含对象结构与字段键', () {
    final schema = const SchemaObject(
      properties: {
        'name': SchemaField(SchemaEnum(['x']), required: true),
      },
      required: ['name'],
    );
    final g = SchemaToGrammar.toGBNF(schema);
    // 字段键名出现在 GBNF（被字面引号包裹，故断言不含外引号的键名子串）。
    expect(g, contains('name'));
    expect(g, contains('"{"'));
    expect(g, contains('"}"'));
  });

  test('PolishSkill outputSchema 端到端生成非空 GBNF', () {
    final g = SchemaToGrammar.toGBNF(_polishSchema);
    expect(g, isNotEmpty);
    expect(g, contains('tone'));
    expect(g, contains('text'));
    // root 规则前缀存在。
    expect(g, startsWith('root ::='));
  });

  group('G6 标量类型 GBNF（Phase 1a Nyquist 补测）', () {
    test('SchemaString → string', () {
      expect(SchemaToGrammar.toGBNF(const SchemaString()), 'root ::= string');
    });

    test('SchemaNumber → [0-9]+ ("." [0-9]+)?', () {
      expect(SchemaToGrammar.toGBNF(const SchemaNumber()),
          'root ::= [0-9]+ ("." [0-9]+)?');
    });

    test('SchemaBool → "true" | "false"', () {
      expect(SchemaToGrammar.toGBNF(const SchemaBool()),
          'root ::= "true" | "false"');
    });
  });
}
