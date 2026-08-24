import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/llm/manifest/schema_node_codec.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';

void main() {
  group('SchemaNodeCodec.parseSchema', () {
    test('解析 object + string + enum 方言', () {
      final schema = SchemaNodeCodec.parseSchema({
        'type': 'object',
        'properties': {
          'text': {'type': 'string', 'description': '待润色文本'},
          'style': {
            'type': 'string',
            'enum': ['natural', 'formal', 'concise', 'friendly'],
            'description': '润色风格',
          },
        },
        'required': ['text'],
      });
      expect(schema, isA<SchemaObject>());
      expect(schema.properties.keys, containsAll(['text', 'style']));
      expect(schema.properties['text']!.node, isA<SchemaString>());
      final style = schema.properties['style']!.node as SchemaEnum;
      expect(style.values, ['natural', 'formal', 'concise', 'friendly']);
      expect(schema.required, ['text']);
      // required 数组权威同步字段级 required。
      expect(schema.properties['text']!.required, isTrue);
    });

    test('解析 bool / number / oneOf union 方言', () {
      final schema = SchemaNodeCodec.parseSchema({
        'type': 'object',
        'properties': {
          'active': {'type': 'bool'},
          'count': {'type': 'number'},
          'choice': {
            'oneOf': [
              {'type': 'string'},
              {'type': 'object', 'properties': {}, 'required': []},
            ],
          },
        },
        'required': [],
      });
      expect(schema.properties['active']!.node, isA<SchemaBool>());
      expect(schema.properties['count']!.node, isA<SchemaNumber>());
      final union = schema.properties['choice']!.node as SchemaUnion;
      expect(union.options, hasLength(2));
    });

    test('顶层非 object 抛 ManifestParseException', () {
      expect(
        () => SchemaNodeCodec.parseSchema({'type': 'string'}),
        throwsA(isA<Exception>()),
      );
    });

    test('未知 type 抛异常', () {
      expect(
        () => SchemaNodeCodec.parseSchema({
          'type': 'object',
          'properties': {
            'bad': {'type': 'array'},
          },
          'required': [],
        }),
        throwsA(isA<Exception>()),
      );
    });
  });
}
