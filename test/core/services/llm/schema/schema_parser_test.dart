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
      expect(
        SchemaParser.parse('{"outer":{"inner":"z"}}', nestedSchema),
        isNull,
      );
    });
  });

  group('G7 SchemaUnion 多选一校验（2026-08-09 根治工具调用空参数）', () {
    // 单服务 envelope：{tool:(weather), arguments:{city(必填)}}。
    final weatherEnvelope = const SchemaObject(
      properties: {
        'tool': SchemaField(SchemaEnum(['weather']), required: true),
        'arguments': SchemaField(
          SchemaObject(
            properties: {'city': SchemaField(SchemaString(), required: true)},
            required: ['city'],
          ),
          required: true,
        ),
      },
      required: ['tool', 'arguments'],
    );

    test('空 arguments（缺必填 city）被拦截', () {
      const empty = '{"tool":"weather","arguments":{}}';
      expect(
        SchemaParser.parse(empty, weatherEnvelope),
        isNull,
        reason: 'arguments 缺必填参数 city 应被拦截，避免 call_service 反复失败',
      );
    });

    test('含必填 city 的合法调用通过', () {
      const ok = '{"tool":"weather","arguments":{"city":"北京"}}';
      final r = SchemaParser.parse(ok, weatherEnvelope);
      expect(r, isNotNull);
      expect(r!['arguments']['city'], '北京');
    });

    test('多服务 union 各分支参数各自约束', () {
      final webEnvelope = const SchemaObject(
        properties: {
          'tool': SchemaField(SchemaEnum(['web_search']), required: true),
          'arguments': SchemaField(
            SchemaObject(
              properties: {
                'query': SchemaField(SchemaString(), required: true),
              },
              required: ['query'],
            ),
            required: true,
          ),
        },
        required: ['tool', 'arguments'],
      );
      final union = SchemaUnion([weatherEnvelope, webEnvelope]);
      // weather 分支缺 city 被拦截
      expect(
        SchemaParser.parse('{"tool":"weather","arguments":{}}', union),
        isNull,
      );
      // web_search 分支缺 query 被拦截
      expect(
        SchemaParser.parse('{"tool":"web_search","arguments":{}}', union),
        isNull,
      );
      // 各自合法调用通过
      expect(
        SchemaParser.parse(
          '{"tool":"weather","arguments":{"city":"北京"}}',
          union,
        ),
        isNotNull,
      );
      expect(
        SchemaParser.parse(
          '{"tool":"web_search","arguments":{"query":"新闻"}}',
          union,
        ),
        isNotNull,
      );
    });

    test('选 A 分支却用 B 分支参数（tool 与 arguments 不匹配）被拦截', () {
      // weather 分支要求 city；query 是 web_search 的参数，不应通过 weather 分支。
      final webEnvelope = const SchemaObject(
        properties: {
          'tool': SchemaField(SchemaEnum(['web_search']), required: true),
          'arguments': SchemaField(
            SchemaObject(
              properties: {
                'query': SchemaField(SchemaString(), required: true),
              },
              required: ['query'],
            ),
            required: true,
          ),
        },
        required: ['tool', 'arguments'],
      );
      final union = SchemaUnion([weatherEnvelope, webEnvelope]);
      expect(
        SchemaParser.parse(
          '{"tool":"weather","arguments":{"query":"新闻"}}',
          union,
        ),
        isNull,
        reason: 'weather 分支不认 query 参数（tool 与 arguments 结构应一致）',
      );
    });
  });
}
