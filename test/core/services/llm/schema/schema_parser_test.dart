import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_parser.dart';

/// PolishSkill 风格 outputSchema：{ tone: enum, text: string(必填) }。
SchemaObject get _polishSchema => const SchemaObject(
      properties: {
        'tone': SchemaField(SchemaEnum(['formal', 'casual'])),
        'text': SchemaField(SchemaEnum(['ok']), required: true),
      },
      required: ['text'],
    );

void main() {
  test('合法 JSON 含 enum/required 通过', () {
    const response = '{"tone":"formal","text":"ok"}';
    final result = SchemaParser.parse(response, _polishSchema);
    expect(result, isNotNull);
    expect(result!['tone'], 'formal');
    expect(result['text'], 'ok');
  });

  test('缺失必填字段返回 null', () {
    const response = '{"tone":"formal"}';
    expect(SchemaParser.parse(response, _polishSchema), isNull);
  });

  test('非法 JSON 返回 null', () {
    const response = '{not json';
    expect(SchemaParser.parse(response, _polishSchema), isNull);
  });

  test('enum 值越界返回 null', () {
    const response = '{"tone":"unknown","text":"ok"}';
    expect(SchemaParser.parse(response, _polishSchema), isNull);
  });

  test('类型不符（text 非 enum 值）返回 null', () {
    const response = '{"tone":"formal","text":"not-enum"}';
    expect(SchemaParser.parse(response, _polishSchema), isNull);
  });

  test('顶层非 Map（如数组）返回 null', () {
    const response = '[{"text":"ok"}]';
    expect(SchemaParser.parse(response, _polishSchema), isNull);
  });

  group('G5 嵌套 SchemaObject 校验（Phase 1a Nyquist 补测）', () {
    final nestedSchema = const SchemaObject(
      required: ['outer'],
      properties: {
        'outer': SchemaField(
          SchemaObject(
            required: ['inner'],
            properties: {
              'inner': SchemaField(SchemaEnum(['a', 'b']), required: true),
            },
          ),
          required: true,
        ),
      },
    );

    test('嵌套结构合法时解析成功', () {
      final r = SchemaParser.parse('{"outer":{"inner":"a"}}', nestedSchema);
      expect(r, isNotNull);
      expect(r!['outer']['inner'], 'a');
    });

    test('嵌套必填缺失时返回 null', () {
      expect(SchemaParser.parse('{"outer":{}}', nestedSchema), isNull);
    });

    test('嵌套 enum 越界时返回 null', () {
      expect(SchemaParser.parse('{"outer":{"inner":"z"}}', nestedSchema), isNull);
    });
  });
}
