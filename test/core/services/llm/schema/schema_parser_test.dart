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
}
