import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/llm/observability/trace_event.dart';

void main() {
  group('TraceEvent 序列化', () {
    test('SkillTraceEvent 往返', () {
      final ev = SkillTraceEvent(
        timestamp: DateTime.utc(2026, 1, 1),
        skillName: 'polish',
        version: '1.0.0',
        input: <String, dynamic>{'text': 'hi'},
        output: <String, dynamic>{'action': 'skip'},
        elapsedMs: 123,
        error: null,
      );
      final json = ev.toJson();
      final back = TraceEvent.fromJson(json) as SkillTraceEvent;
      expect(back.skillName, 'polish');
      expect(back.version, '1.0.0');
      expect(back.elapsedMs, 123);
      expect(back.input, <String, dynamic>{'text': 'hi'});
      expect(back.output, <String, dynamic>{'action': 'skip'});
      expect(back.error, isNull);
    });

    test('SkillTraceEvent error 字段往返保持字符串类型一致', () {
      // CR-01：error 在内存实例即存为人类可读字符串，与文件 JSON 还原路径类型一致。
      final ev = SkillTraceEvent(
        timestamp: DateTime.utc(2026, 1, 1),
        skillName: 'polish',
        version: '1.0.0',
        elapsedMs: 10,
        error: 'boom',
      );
      final json = ev.toJson();
      expect(json['error'], isA<String>());
      final back = TraceEvent.fromJson(json) as SkillTraceEvent;
      expect(back.error, isA<String>());
      expect(back.error, 'boom');
    });

    test('AgentTraceEvent 往返', () {
      final ev = AgentTraceEvent(
        timestamp: DateTime.utc(2026, 1, 1),
        stage: 'plan',
        thoughts: 'think',
        elapsedMs: 5,
      );
      final back = TraceEvent.fromJson(ev.toJson()) as AgentTraceEvent;
      expect(back.stage, 'plan');
      expect(back.thoughts, 'think');
      expect(back.elapsedMs, 5);
    });

    test('fromJson 按 kind 分发', () {
      final now = DateTime.now().toIso8601String();
      expect(
        TraceEvent.fromJson(<String, dynamic>{
          'kind': 'agent',
          'timestamp': now,
          'stage': 'x',
          'elapsedMs': 0,
        }),
        isA<AgentTraceEvent>(),
      );
      expect(
        TraceEvent.fromJson(<String, dynamic>{
          'kind': 'skill',
          'timestamp': now,
          'skillName': 'p',
          'version': '1',
          'elapsedMs': 0,
        }),
        isA<SkillTraceEvent>(),
      );
      // 缺省 kind 视为 skill（向后兼容）。
      expect(
        TraceEvent.fromJson(<String, dynamic>{
          'timestamp': now,
          'skillName': 'p',
          'version': '1',
          'elapsedMs': 0,
        }),
        isA<SkillTraceEvent>(),
      );
    });
  });
}
