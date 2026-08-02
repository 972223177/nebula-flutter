// ToolResultMessage / UnknownServiceException 单测（Phase 10，FC-03 契约）。
//
// 命令铁律：本项目统一用 `flutter test`（禁止 `dart test`）。
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/error/app_exceptions.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart'
    show ChatMessage;
import 'package:nebula_flutter/features/ai/data/tool_calling/tool_definition.dart';

void main() {
  group('ToolResultMessage.toChatMessage', () {
    test('output 为结构化数据时序列化为 tool:<name> result=<output>（A5）', () {
      final msg = ToolResultMessage(
        toolName: 'web_search',
        output: {'formatted': '结果'},
      );
      final chat = msg.toChatMessage();
      expect(chat.role, 'assistant');
      expect(chat.content, contains('tool:web_search'));
      expect(chat.content, contains('result={formatted: 结果}'));
    });

    test('output 为字符串时直接透传（A5）', () {
      final msg = ToolResultMessage(toolName: 'weather', output: '晴');
      final chat = msg.toChatMessage();
      expect(chat.content, 'tool:weather result=晴');
    });

    test('output 为 null 时 result= 空（A5）', () {
      final msg = ToolResultMessage(toolName: 'weather', output: null);
      final chat = msg.toChatMessage();
      expect(chat.content, 'tool:weather result=');
    });

    test('携带 raw 原始 resultJson（A5）', () {
      final msg = ToolResultMessage(
        toolName: 'web_search',
        output: '结果',
        raw: '{"formatted":"结果"}',
      );
      expect(msg.raw, '{"formatted":"结果"}');
    });
  });

  group('UnknownServiceException', () {
    test('继承 AppException 且携带 serviceId（FC-03）', () {
      final e = UnknownServiceException('svc_nonexistent');
      expect(e, isA<AppException>());
      expect(e.serviceId, 'svc_nonexistent');
    });

    test('toString 含 serviceId（FC-03）', () {
      final e = UnknownServiceException('svc_web_search');
      expect(e.toString(), contains('svc_web_search'));
    });

    test('可携带自定义 message（FC-03）', () {
      final e = UnknownServiceException('svc_x', '自定义错误');
      expect(e.message, '自定义错误');
    });
  });
}
