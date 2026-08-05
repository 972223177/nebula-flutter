import 'package:flutter_test/flutter_test.dart';
import 'package:llamadart/llamadart.dart';

import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';
import 'package:nebula_flutter/features/ai/data/output_filter.dart';
import 'package:nebula_flutter/features/ai/data/smart_reply_service.dart';

/// 捕获型 Fake LlmRuntime：记录传入 [generate] 的 messages（用于断言
/// chat template 应用），并按 [tokens] 产出固定 token 序列（绕过 LLM 非确定性）。
///
/// 接线（gsd1.4）：SmartReplyService 经 LlmRuntime 统一推理通道，
/// 测试用 FakeRuntime 替代真实 ModelManager，验证 prompt + 解析 + 校验链路。
class _CapturingFakeRuntime extends LlmRuntime {
  _CapturingFakeRuntime({this.tokens = '- 回复一\n- 回复二\n- 回复三'});

  /// 产出的固定 token 序列（需匹配回复格式：每条 "- " 开头）。
  final String tokens;

  /// 最近一次 generate 收到的消息列表（断言 chat template 应用的依据）。
  ///
  /// 类型为 [ChatMessage]（core 轻量类型），SmartReplyService 内部已将
  /// [LlamaChatMessage] 转换为此类型。断言 content 不变（均为 String）。
  List<ChatMessage>? lastMessages;

  @override
  Stream<String> generate({
    required List<ChatMessage> messages,
    SchemaNode? outputSchema,
    int maxTokens = 256,
    double temp = 0.3,
    double penalty = 1.2,
  }) async* {
    lastMessages = messages;
    yield tokens;
  }

  @override
  void cancel() {}
}

/// 不过滤的 Fake OutputFilter（空词库退化为不过滤，避免依赖 assets 词库）。
class _FakeOutputFilter extends OutputFilter {
  @override
  Future<String> filter(String text) async => text;
}

void main() {
  group('QUAL-03 Golden：SmartReplyService 输出格式约束（Fake Runtime 固定 token）', () {
    test('contextReply 生成 应 产出 2-3 条、每行非空、无编号、无解释、中文起始',
        () async {
      final runtime = _CapturingFakeRuntime();
      final svc = SmartReplyService(runtime, _FakeOutputFilter());
      final history = [
        const LlamaChatMessage.fromText(role: LlamaChatRole.user, text: '在吗'),
      ];
      final all = await svc
          .generate(
            mode: ReplyMode.contextReply,
            history: history,
            conversationId: 'g1',
          )
          .toList();
      final candidates = all.last.candidates;

      // 条数 2-3。
      expect(candidates.length, inInclusiveRange(2, 3));
      for (final c in candidates) {
        // 每行非空。
        expect(c.text.trim(), isNotEmpty);
        // 无编号前缀（如 "1." / "2、" / "3)"）。
        expect(c.text, isNot(matches(RegExp(r'^\d+[.、)]\s*'))));
        // 无解释文字。
        expect(c.text, isNot(contains('注：')));
        expect(c.text, isNot(contains('说明')));
        // 关键词 regex：以 CJK / 字母开头，非符号汤。
        expect(c.text, matches(RegExp(r'^[\u4e00-\u9fffA-Za-z]')));
      }
    });

    test('contextReply 生成 应 经 chat template 注入 system 格式指令', () async {
      final runtime = _CapturingFakeRuntime();
      final svc = SmartReplyService(runtime, _FakeOutputFilter());
      await svc
          .generate(
            mode: ReplyMode.contextReply,
            history: const [
              LlamaChatMessage.fromText(role: LlamaChatRole.user, text: '在吗'),
            ],
            conversationId: 'g3',
          )
          .toList();

      // 断言 prompt 经 SmartReplyPrompts 组装：system 消息含「建议」格式指令关键字。
      expect(runtime.lastMessages, isNotNull);
      expect(
        runtime.lastMessages!.any((m) => m.content.contains('建议')),
        isTrue,
      );
    });

    test('敏感词候选 应 经 OutputFilter 打码（星号替换、原词不出现）', () async {
      // FakeRuntime 产出含敏感词的候选，注入带词库 OutputFilter 验证打码生效。
      final runtime = _CapturingFakeRuntime(
        tokens: '- 这是机密内容\n- 正常回复',
      );
      final svc = SmartReplyService(
        runtime,
        OutputFilter(initialWords: ['机密']),
      );
      final all = await svc
          .generate(
            mode: ReplyMode.contextReply,
            history: const [
              LlamaChatMessage.fromText(role: LlamaChatRole.user, text: '在吗'),
            ],
            conversationId: 'g5',
          )
          .toList();
      final candidates = all.last.candidates;

      expect(candidates, isNotEmpty);
      // 至少一条被命中打码。
      expect(candidates.any((c) => c.text.contains('*')), isTrue);
      // 原敏感词不应以明文出现。
      for (final c in candidates) {
        expect(c.text, isNot(contains('机密')));
      }
    });
  });
}
