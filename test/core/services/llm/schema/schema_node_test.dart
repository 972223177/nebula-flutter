import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';

void main() {
  test('SchemaObject.toJsonSchema 含 type/properties/required', () {
    final schema = const SchemaObject(
      properties: {
        'text': SchemaField(
          SchemaEnum(['a', 'b']),
          description: '候选文本',
          required: true,
        ),
        'score': SchemaField(SchemaEnum(['low', 'high'])),
      },
      required: ['text'],
    );
    final json = schema.toJsonSchema();
    expect(json['type'], 'object');
    expect(json['required'], ['text']);
    final props = json['properties'] as Map<String, dynamic>;
    expect(props['text']['enum'], ['a', 'b']);
    expect(props['text']['description'], '候选文本');
    expect(props['score']['enum'], ['low', 'high']);
  });

  test('SchemaEnum.toJsonSchema 含 type=string 与 enum 列表', () {
    const schema = SchemaEnum(['formal', 'concise']);
    final json = schema.toJsonSchema();
    expect(json['type'], 'string');
    expect(json['enum'], ['formal', 'concise']);
  });

  test('嵌套 SchemaObject 递归生成子 properties', () {
    final inner = const SchemaObject(
      properties: {
        'nested': SchemaField(SchemaEnum(['x']), required: true),
      },
      required: ['nested'],
    );
    final outer = SchemaObject(
      properties: {'wrapper': SchemaField(inner)},
    );
    final json = outer.toJsonSchema();
    final props = json['properties'] as Map<String, dynamic>;
    final innerJson = props['wrapper'] as Map<String, dynamic>;
    expect(innerJson['type'], 'object');
    expect(
      (innerJson['properties'] as Map<String, dynamic>)['nested']['enum'],
      ['x'],
    );
  });
}
