import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/llm/core/skill_doc_template.dart';

void main() {
  group('renderSkillDoc', () {
    final metaJson = <String, dynamic>{
      'name': 'polish',
      'version': '1.0.0',
      'description': '优化用户输入的表达',
      'involvesLLM': true,
      'riskLevel': 'low',
      'costEstimate': <String, dynamic>{
        'tokens': 100,
        'durationMs': 2000,
        'level': 'moderate',
      },
      'inputSchema': <String, dynamic>{
        'type': 'object',
        'properties': <String, dynamic>{
          'text': <String, dynamic>{'type': 'string', 'description': '待润色文本'},
        },
        'required': <String>['text'],
      },
      'outputSchema': <String, dynamic>{
        'type': 'object',
        'properties': <String, dynamic>{
          'action': <String, dynamic>{'type': 'string'},
        },
      },
      'dependencies': <String>['output_filter'],
    };

    test('输出含 YAML frontmatter', () {
      final doc = renderSkillDoc(metaJson);
      expect(doc.startsWith('---'), isTrue);
      expect(doc, contains('name: polish'));
      expect(doc, contains('version: 1.0.0'));
      expect(doc, contains('involvesLLM: true'));
      expect(doc, contains('riskLevel: low'));
      expect(doc, contains('costEstimate:'));
    });

    test('输出含描述 / 风险 / 成本 / 依赖小节', () {
      final doc = renderSkillDoc(metaJson);
      expect(doc, contains('优化用户输入的表达'));
      expect(doc, contains('## Risk'));
      expect(doc, contains('## Cost'));
      expect(doc, contains('tokens: 100'));
      expect(doc, contains('## Dependencies'));
      expect(doc, contains('- output_filter'));
    });

    test('输出含 Input/Output Schema 代码块', () {
      final doc = renderSkillDoc(metaJson);
      expect(doc, contains('## Input Schema'));
      expect(doc, contains('## Output Schema'));
      expect(doc, contains('```json'));
    });
  });
}
