import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:llamadart/llamadart.dart';

import 'package:nebula_flutter/core/services/llm/runtime/inference_channel.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llamadart_runtime.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_to_grammar.dart';

/// 记录传入 streamChat 参数并回放伪造流的 Fake InferenceChannel。
class FakeInferenceChannel implements InferenceChannel {
  String? lastGrammar;
  List<LlamaChatMessage>? lastHistory;
  bool cancelled = false;

  @override
  Stream<String> streamChat(
    List<LlamaChatMessage> history, {
    int maxTokens = 256,
    double temp = 0.4,
    double penalty = 1.1,
    bool enableThinking = false,
    String? grammar,
  }) {
    lastHistory = history;
    lastGrammar = grammar;
    // 每次调用返回独立流控制器，避免 "already listened"。
    final controller = StreamController<String>();
    // 立即回放若干 chunk 后关闭（模拟推理完成）。
    final chunks = ['hello', ' world'];
    for (final c in chunks) {
      if (!controller.isClosed) controller.add(c);
    }
    // 用 Future 微任务关闭，避免同步 close 导致 listen 未建立。
    Future.microtask(() {
      if (!controller.isClosed) controller.close();
    });
    return controller.stream;
  }

  void cancelStream() {
    cancelled = true;
  }
}

void main() {
  test('LlamadartRuntime 实现 LlmRuntime 且 supportsPlanning=false', () {
    final rt = LlamadartRuntime(FakeInferenceChannel());
    expect(rt, isA<LlmRuntime>());
    expect(rt.supportsPlanning, isFalse);
  });

  test('generate 将 outputSchema→GBNF 注入 streamChat 的 grammar', () async {
    final fake = FakeInferenceChannel();
    final rt = LlamadartRuntime(fake);
    const schema = SchemaEnum(['a', 'b']);
    final expectedGrammar = SchemaToGrammar.toGBNF(schema);

    final stream = rt.generate(
      messages: const [ChatMessage(role: 'user', content: 'hi')],
      outputSchema: schema,
    );
    final collected = await stream.toList();

    expect(collected, ['hello', ' world']);
    // grammar 应透传为预生成的 GBNF 串。
    expect(fake.lastGrammar, expectedGrammar);
    // 本地 ChatMessage 应映射为 llamadart LlamaChatMessage（user 角色）。
    expect(fake.lastHistory, isNotNull);
    expect(fake.lastHistory!.length, 1);
  });

  test('outputSchema 为空时 grammar 为 null（非约束流）', () async {
    final fake = FakeInferenceChannel();
    final rt = LlamadartRuntime(fake);
    await rt
        .generate(
          messages: const [ChatMessage(role: 'system', content: 's')],
          outputSchema: null,
        )
        .toList();
    expect(fake.lastGrammar, isNull);
  });

  test('cancel 可在不抛异常下停止生成流', () async {
    final fake = FakeInferenceChannel();
    final rt = LlamadartRuntime(fake);
    final sub = rt
        .generate(
          messages: const [ChatMessage(role: 'user', content: 'x')],
        )
        .listen((_) {});
    // 外部取消：应清理底层订阅，不抛异常（孤立流不会在超时后抛未捕获异常）。
    rt.cancel();
    await sub.cancel();
    // 再次生成仍可用（cancel 不影响后续实例）。
    final stream2 = rt.generate(
      messages: const [ChatMessage(role: 'user', content: 'y')],
    );
    expect(await stream2.toList(), ['hello', ' world']);
    expect(fake.cancelled, isFalse); // cancel 走底层订阅而非标记 fake 字段
  });
}
