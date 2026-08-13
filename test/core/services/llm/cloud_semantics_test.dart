/// 决策 3：isCloudRuntimeOf 纯判定单测。
///
/// 验证「runtime 是否云端」语义：云端（isLocal=false）→true、本地（isLocal=true）
/// →false。`isCloudRuntime(Ref)` 的 `ref.read` 解析 + 失败兜底由 Notifier 生产
/// 路径（ai_assistant / smart_reply）集成覆盖，此处测其纯逻辑内核。
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/llm/cloud_semantics.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';

/// 可控 isLocal 的 Fake runtime（模拟本地/云端推理来源）。
class _FakeRuntime extends LlmRuntime {
  final bool local;
  const _FakeRuntime({this.local = false});
  @override
  bool get isLocal => local;
  @override
  Stream<String> generate({
    required List<ChatMessage> messages,
    SchemaNode? outputSchema,
    int maxTokens = 256,
    double temp = 0.3,
    double penalty = 1.2,
  }) =>
      const Stream.empty();
  @override
  void cancel() {}
}

void main() {
  test('云端 runtime（isLocal=false）isCloudRuntimeOf 返回 true', () {
    expect(isCloudRuntimeOf(const _FakeRuntime(local: false)), isTrue);
  });

  test('本地 runtime（isLocal=true）isCloudRuntimeOf 返回 false', () {
    expect(isCloudRuntimeOf(const _FakeRuntime(local: true)), isFalse);
  });
}
