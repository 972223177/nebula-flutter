import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/llm/agent/agent.dart';
import 'package:nebula_flutter/core/services/llm/agent/agent_event.dart';
import 'package:nebula_flutter/core/services/llm/core/skill.dart';

/// 穷尽消费全部 AgentEvent 子类（无 default）；编译通过即证明 sealed 穷尽。
String describe(AgentEvent e) => switch (e) {
      ThinkingEvent(:final thought) => 'thinking: $thought',
      SkillStartEvent(:final skill, :final input) => 'start: $skill $input',
      SkillResultEvent(:final skill, :final result) =>
        'result: $skill ${result.isSuccess}',
      MessageEvent(:final message) => 'message: $message',
      TokenEvent(:final chunk) => 'token: $chunk',
      DoneEvent(:final result) => 'done: ${result.runtimeType}',
      ErrorEvent(:final error) => 'error: $error',
    };

/// 穷尽消费全部 AgentResult 终态（无 default）。
String describeResult(AgentResult r) => switch (r) {
      AgentSuccess(:final steps) => 'success(${steps.length})',
      AgentFailure(:final error) => 'failure: $error',
      AgentEmpty() => 'empty',
    };

void main() {
  group('AgentEvent', () {
    test('switch 穷尽匹配 应 编译通过且覆盖全部 7 子类', () {
      final events = <AgentEvent>[
        const ThinkingEvent('routing...'),
        const SkillStartEvent('PolishSkill', {'text': 'x'}),
        const SkillResultEvent('PolishSkill', SkillSuccess({'ok': true})),
        const MessageEvent('done'),
        const TokenEvent('hello'),
        const DoneEvent(AgentEmpty()),
        const ErrorEvent('boom'),
      ];
      for (final e in events) {
        expect(describe(e), isA<String>());
      }
      expect(describe(const ErrorEvent('boom')), 'error: boom');
      expect(describe(const ThinkingEvent('t')), 'thinking: t');
    });

    test('AgentResult switch 穷尽匹配 应 覆盖 success/failure/empty', () {
      expect(describeResult(const AgentSuccess([])), 'success(0)');
      expect(describeResult(const AgentFailure('err')), 'failure: err');
      expect(describeResult(const AgentEmpty()), 'empty');
    });

    test('AgentEvent 子类 应是 不可变值对象', () {
      const a = ThinkingEvent('x');
      const b = ThinkingEvent('x');
      expect(a, equals(b));
      expect(a.thought, 'x');
    });
  });

  group('AgentResult', () {
    test('AgentSuccess 应 持有按序步骤', () {
      const r = AgentSuccess([
        SkillSuccess({'a': 1}),
        SkillFailure('oops'),
      ]);
      expect(r.steps.length, 2);
      expect(r.steps.first.isSuccess, isTrue);
      expect(r.steps.last.isSuccess, isFalse);
    });

    test('AgentEmpty 应是 单例式安全态', () {
      const a = AgentEmpty();
      const b = AgentEmpty();
      expect(a, equals(b));
    });
  });
}
