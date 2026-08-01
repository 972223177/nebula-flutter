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
  test('SchemaEnum 生成含字面量枚举分支（引号化）', () {
    const schema = SchemaEnum(['a', 'b', 'c']);
    final g = SchemaToGrammar.toGBNF(schema);
    // 枚举值已引号化：`"\"a\""` → 输出 `"a"`（合法 JSON 字符串），非裸词 `a`。
    expect(g, contains('"\\"a\\""'));
    expect(g, contains('"\\"b\\""'));
    expect(g, contains('"\\"c\\""'));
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
    // afterColon 形如 `" ( "\"formal\"" | "\"casual\"" ) ...`（枚举值已引号化，
    // 以产出合法 JSON 字符串"。"
    expect(afterColon, contains('( "\\"formal\\"" | "\\"casual\\"" )'),
        reason: '枚举字段取值应以括号分组，且值需引号化产出合法 JSON');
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

  test('对象字段间必须用逗号字面量分隔（生成合法 JSON，根因回归）', () {
    // 回归：grammar 生成的文本需被下游 SchemaParser 用 jsonDecode 解析为合法
    // JSON，JSON 对象字段间必须用逗号分隔。若仅靠空格分隔，输出形如
    // `{"action":"polish" "text":...}` 非法 JSON → jsonDecode 抛 FormatException
    // → 业务层报「输出格式无法识别」。断言字段间使用 `","` 字面量分隔。
    final g = SchemaToGrammar.toGBNF(_polishSchema);
    // 字段间必须有逗号分隔（生成合法 JSON）。逗号必须包进引号字面量 `","`
    // （裸逗号 `,` 同样不是 GBNF 合法元素起始，会触发 expecting newline or end）。
    // 实际 grammar 用 `parts.join(' "," ')`，字段间形如 `"skip" "," "\""text\""`。
    expect(g, contains('","'),
        reason: 'JSON 字段间必须用引号字面量 "," 分隔，生成合法 JSON');
    // 逗号出现在字段边界（枚举分组 `)` 之后），而非字段名内部。
    expect(g, contains(') "," "'),
        reason: '逗号应作为字段间分隔，位于前字段值之后');
  });

  test('对象键值间的冒号必须是引号字面量 ":"（裸冒号根因回归）', () {
    // 回归：GBNF 序列元素只认引号字面量 / 字符类 / 规则引用 / 分组 / `.`，
    // **裸 ` : ` 中的冒号不是任何合法元素起始**，解析器遇到裸 `:` 会提前结束
    // 序列，剩余字符触发原生 `expecting newline or end`，进而
    // `failed to initialize the requested grammar sampler`。官方
    // json_schema_to_grammar.py 用 `"\"" space ":" space ...` 把 `:` 包进引号
    // 字面量。断言生成的 grammar 使用 `":"` 字面量且不含裸 ` : ` 分隔。
    final g = SchemaToGrammar.toGBNF(_polishSchema);
    expect(g, contains('":"'),
        reason: '键值分隔冒号必须写成引号字面量 "":"" 而非裸冒号');
    // 裸 ` : `（冒号两侧为裸空格）应不存在：正确形态是字段名引号闭合后紧跟
    // `":"` 字面量，中间无裸空格。
    expect(g, isNot(contains(' : ')),
        reason: '冒号不得裸写，必须包进引号字面量 "":""');
    // 字段名应紧邻 `":"` 字面量：`"\"tone\""":" ...`。
    expect(g, contains('"\\"tone\\""":"'),
        reason: '字段名引号闭合后应紧跟 ":" 字面量，无裸空格');
  });

  group('G6 标量类型 GBNF（Phase 1a Nyquist 补测）', () {
    test('SchemaString → string（引用自包含规则 + char 白名单）', () {
      final g = SchemaToGrammar.toGBNF(const SchemaString());
      // root 引用 string，且 grammar 末尾必须显式定义 char + string 规则
      // （llamadart 解析器不提供 llama.cpp 原生的 string 内置规则，未定义会报
      // `Undefined rule identifier 'string'`）。
      expect(g, startsWith('root ::= string'));
      expect(g, contains('string ::= "\\"" char* "\\""'),
          reason: 'string 规则应使用 char* 白名单（排除 "），避免 .* 贪婪截断');
      expect(g, contains('char ::= [a-zA-Z0-9'),
          reason: '必须自包含定义 char 白名单规则，string 依赖它');
    });

    test('SchemaNumber → [0-9]+ ("." [0-9]+)?', () {
      expect(SchemaToGrammar.toGBNF(const SchemaNumber()),
          startsWith('root ::= [0-9]+ ("." [0-9]+)?'));
    });

    test('SchemaBool → ( "true" | "false" )', () {
      expect(SchemaToGrammar.toGBNF(const SchemaBool()),
          startsWith('root ::= ( "true" | "false" )'));
    });
  });
}
