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

  test('枚举作为对象字段时 | 必须括号分组（根因回归）', () {
    // 回归：之前生成的 `: "formal" | "casual"` 中 `|` 与外层对象序列冲突，
    // 会让 llama.cpp 编译 grammar 失败（failed to initialize the requested
    // grammar sampler）。必须用括号把枚举分支框住。
    final g = SchemaToGrammar.toGBNF(_polishSchema);
    final toneIdx = g.indexOf('tone');
    final nextColon = g.indexOf(':', toneIdx);
    final afterColon = g.substring(nextColon + 1).trim();
    expect(afterColon, startsWith('('),
        reason: '枚举字段取值应以括号分组，避免 | 提升优先级破坏对象规则');
    expect(afterColon, contains('|'));
  });

  test('PolishSkill outputSchema 端到端生成非空 GBNF', () {
    final g = SchemaToGrammar.toGBNF(_polishSchema);
    expect(g, isNotEmpty);
    expect(g, contains('tone'));
    expect(g, contains('text'));
    // root 规则前缀存在。
    expect(g, startsWith('root ::='));
  });

  test('对象字段名必须作为字面量 token（不被当成规则引用，真正的根因回归）', () {
    // 回归：字段名必须生成 `"\"action\""` 这种整体字面量 token，绝不能写成
    // `"\"" action "\""` 三段式（会把裸 `action` 暴露为未定义规则引用，触发
    // 原生解析 `error parsing grammar: expecting newline or end`，进而
    // `failed to initialize the requested grammar sampler`）。
    final g = SchemaToGrammar.toGBNF(_polishSchema);
    // 正确形态：字段名被引号字面量完整包裹，key 两侧紧邻反斜杠转义引号，
    // 不会被空格孤立成裸规则引用（如 ` action `）。
    expect(g, isNot(contains(' action ')),
        reason: '字段名不得暴露为裸规则引用，必须嵌在字面量引号内');
    expect(g, contains('"\\"tone\\""'),
        reason: '字段名应整体作为字面量 token："\\"tone\\""');
    expect(g, contains('"\\"text\\""'));
  });

  test('对象字段间必须空格分隔（不含逗号，根因回归）', () {
    // 回归：GBNF（llama.cpp）不支持逗号作为分隔符，字段间只能空格分隔。
    // 之前用 `, ` 分隔会触发原生解析 `error parsing grammar: expecting
    // newline or end`，进而 `failed to initialize the requested grammar
    // sampler`。断言生成的 grammar 中不存在 `, ` 这样的字段分隔。
    final g = SchemaToGrammar.toGBNF(_polishSchema);
    expect(g, isNot(contains(', ')),
        reason: 'GBNF 对象字段间不能用逗号分隔，只能用空格');
    // 字段之间确有空格分隔（而非挤在一起）。
    expect(g, contains(' : '));
    // 单字段枚举值内部允许 `| ` 但字段边界不允许逗号。
    expect(g, isNot(contains('", "')));
  });

  group('G6 标量类型 GBNF（Phase 1a Nyquist 补测）', () {
    test('SchemaString → string', () {
      expect(SchemaToGrammar.toGBNF(const SchemaString()), 'root ::= string');
    });

    test('SchemaNumber → [0-9]+ ("." [0-9]+)?', () {
      expect(SchemaToGrammar.toGBNF(const SchemaNumber()),
          'root ::= [0-9]+ ("." [0-9]+)?');
    });

    test('SchemaBool → ( "true" | "false" )', () {
      expect(SchemaToGrammar.toGBNF(const SchemaBool()),
          'root ::= ( "true" | "false" )');
    });
  });
}
