import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/llm/observability/agent_tracer.dart';
import 'package:nebula_flutter/core/services/llm/observability/file_tracer.dart';
import 'package:nebula_flutter/core/services/llm/observability/trace_event.dart';

void main() {
  group('FileTracer', () {
    late Directory tmp;
    late FileTracer tracer;
    late List<TraceEvent> received;
    late StreamSubscription<TraceEvent> sub;

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('tracer_test_');
      tracer = FileTracer('${tmp.path}/trace.log');
      received = <TraceEvent>[];
      sub = tracer.stream.listen(received.add);
    });

    tearDown(() async {
      await sub.cancel();
      await tracer.dispose();
      if (tmp.existsSync()) await tmp.delete(recursive: true);
    });

    test('trace 追加写文件并广播 SkillTraceEvent', () async {
      SkillTracer(tracer)
          .start('polish', version: '1.0.0', input: <String, dynamic>{'text': 'hi'})
          .complete(<String, dynamic>{'ok': true});
      // 对齐异步写盘（W1：写入已改为串行化异步，需 flush 后文件才落定）。
      await tracer.flush();

      expect(received, hasLength(1));
      final ev = received.first as SkillTraceEvent;
      expect(ev.skillName, 'polish');

      final file = File('${tmp.path}/trace.log');
      expect(file.existsSync(), isTrue);
      final lines = file.readAsLinesSync();
      expect(lines, hasLength(1));
      final back = TraceEvent.fromJson(
        jsonDecode(lines.single) as Map<String, dynamic>,
      ) as SkillTraceEvent;
      expect(back.skillName, 'polish');
      expect(back.input, <String, dynamic>{'text': 'hi'});
    });

    test('reset 截断文件', () async {
      SkillTracer(tracer).start('polish').complete(null);
      await tracer.flush();
      expect(File('${tmp.path}/trace.log').readAsLinesSync(), hasLength(1));
      tracer.reset();
      await tracer.flush();
      expect(File('${tmp.path}/trace.log').readAsLinesSync(), isEmpty);
    });
  });
}
