import 'package:flutter_test/flutter_test.dart';
import 'package:llamadart/llamadart.dart';

import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';
import 'package:nebula_flutter/features/ai/data/output_filter.dart';
import 'package:nebula_flutter/features/ai/data/smart_reply_service.dart';

/// generate 返回固定 token 序列的 Fake LlmRuntime。
///
/// 接线（gsd1.4）：SmartReplyService 经 LlmRuntime 统一推理通道，
/// 测试用 FakeRuntime 替代真实 ModelManager，验证 prompt + 解析 + 校验链路。
class FakeRuntime extends LlmRuntime {
  FakeRuntime({this.calls = 0});

  int calls;

  /// 模拟弱模型自由文本（无 `- ` 前缀）输出。
  bool _freeText = false;

  /// 模拟「解释性前置行 + `- ` 前缀行」混排输出。
  bool _mixedText = false;

  @override
  Stream<String> generate({
    required List<ChatMessage> messages,
    SchemaNode? outputSchema,
    int maxTokens = 256,
    double temp = 0.3,
    double penalty = 1.2,
  }) async* {
    calls++;
    if (_freeText) {
      yield '你好啊！有什么可以帮助你的吗？\n现在过得怎么样呢？';
    } else if (_mixedText) {
      yield '好的，我来看看对话。\n- 回复一\n- 回复二';
    } else {
      // 产出需匹配回复格式（每条 "- " 开头），否则 _parse 会归零导致用例失败。
      yield '- 回复一\n- 回复二\n- 回复三';
    }
  }

  @override
  void cancel() {}
}

/// 不过滤的 Fake OutputFilter（避免依赖 assets 词库）。
class FakeOutputFilter extends OutputFilter {
  @override
  Future<String> filter(String text) async => text;
}

void main() {
  test('generate 发射含 2-3 条候选的流（contextReply）', () async {
    final svc = SmartReplyService(FakeRuntime(), FakeOutputFilter());
    final history = [
      const LlamaChatMessage.fromText(role: LlamaChatRole.user, text: '在吗'),
    ];
    final all = await svc
        .generate(
          mode: ReplyMode.contextReply,
          history: history,
          conversationId: 'c1',
        )
        .toList();
    final last = all.last;
    expect(last.candidates.length, 3);
    expect(last.candidates.first.text, '回复一');
  });

  // 2026-08-29 修复：本地弱模型（minicpm5）不遵循 prompt 的 `- ` 前缀格式，
  // 输出自由文本。此前 _parse 只认 `- ` 前缀 → 候选恒为 0。无前缀时回退按行切分。
  test('generate contextReply 弱模型未遵循 - 前缀时应回退按行切分（不归零）',
      () async {
    final runtime = FakeRuntime().._freeText = true;
    final svc = SmartReplyService(runtime, FakeOutputFilter());
    final history = [
      const LlamaChatMessage.fromText(role: LlamaChatRole.user, text: '在吗'),
    ];
    final all = await svc
        .generate(
          mode: ReplyMode.contextReply,
          history: history,
          conversationId: 'c1',
        )
        .toList();
    final last = all.last;
    expect(last.candidates.length, greaterThan(0),
        reason: '弱模型自由文本（无 - 前缀）也应回退为候选，而非 0');
    expect(last.candidates.first.text, contains('你好'),
        reason: '回退应取独立行的实际内容');
  });

  // 有 `- ` 前缀时仍优先（不混入模型可能输出的解释性前置行）。
  test('generate contextReply 有 - 前缀时优先使用前缀行（不混入解释）', () async {
    final runtime = FakeRuntime().._mixedText = true;
    final svc = SmartReplyService(runtime, FakeOutputFilter());
    final history = [
      const LlamaChatMessage.fromText(role: LlamaChatRole.user, text: '在吗'),
    ];
    final all = await svc
        .generate(
          mode: ReplyMode.contextReply,
          history: history,
          conversationId: 'c1',
        )
        .toList();
    final last = all.last;
    expect(last.candidates.length, 2);
    expect(last.candidates[0].text, '回复一');
    expect(last.candidates[1].text, '回复二');
  });

  // 输入润色（<R>/<NONE> 标签解析）已迁移至 PolishSkill（Schema 驱动），
  // 相关场景（skip / 残留标签清除 / 风格切换）见
  // test/features/ai/skill/polish_skill_test.dart，不在本文件覆盖。
}
