import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/llm/observability/agent_tracer.dart';
import 'package:nebula_flutter/core/services/llm/observability/in_memory_tracer.dart';
import 'package:nebula_flutter/core/services/llm/observability/trace_event.dart';

void main() {
  group('SkillTracer', () {
    late InMemoryTracer tracer;
    late List<TraceEvent> received;
    late StreamSubscription<TraceEvent> sub;

    setUp(() {
      tracer = InMemoryTracer();
      received = <TraceEvent>[];
      sub = tracer.stream.listen(received.add);
    });

    tearDown(() => sub.cancel());

    test('start→complete 产生 1 条 SkillTraceEvent 且 elapsedMs 合理', () async {
      final span = SkillTracer(tracer).start(
        'polish',
        version: '1.0.0',
        input: <String, dynamic>{'text': 'hi'},
      );
      await Future<void>.delayed(Duration.zero);
      span.complete(<String, dynamic>{'ok': true});
      await Future<void>.delayed(Duration.zero);

      expect(received, hasLength(1));
      final ev = received.first as SkillTraceEvent;
      expect(ev.skillName, 'polish');
      expect(ev.version, '1.0.0');
      expect(ev.input, <String, dynamic>{'text': 'hi'});
      expect(ev.output, <String, dynamic>{'ok': true});
      expect(ev.error, isNull);
      expect(ev.elapsedMs, greaterThanOrEqualTo(0));
    });

    test('start→fail 标记 error 分支', () async {
      final span = SkillTracer(tracer).start('reply', version: '1.0.0');
      span.fail(Exception('boom'));
      await Future<void>.delayed(Duration.zero);
      expect(received, hasLength(1));
      final ev = received.first as SkillTraceEvent;
      expect(ev.error, isNotNull);
      expect(ev.output, isNull);
    });

    test('裸 trace 归为 AgentTraceEvent', () async {
      tracer.trace('stage.plan');
      await Future<void>.delayed(Duration.zero);
      expect(received, hasLength(1));
      final ev = received.first as AgentTraceEvent;
      expect(ev.stage, 'stage.plan');
    });

    test('reset 清空缓冲、流保持开启', () async {
      SkillTracer(tracer).start('polish').complete(null);
      await Future<void>.delayed(Duration.zero);
      expect(received, hasLength(1));
      // 流保持开启：reset 后新订阅仍能收到后续事件。
      tracer.reset();
      final later = <TraceEvent>[];
      final s2 = tracer.stream.listen(later.add);
      SkillTracer(tracer).start('reply').complete(null);
      await Future<void>.delayed(Duration.zero);
      expect(later, hasLength(1));
      s2.cancel();
    });
  });
}
