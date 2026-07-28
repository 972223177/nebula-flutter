import 'package:flutter_test/flutter_test.dart';
import 'package:llamadart/llamadart.dart';

import 'package:nebula_flutter/core/services/llm/llm_engine_channel.dart';
import 'package:nebula_flutter/core/services/llm/model_manager.dart';
import 'package:nebula_flutter/core/services/platform_capability/platform_capability_detector.dart';
import 'package:nebula_flutter/features/ai/data/output_filter.dart';
import 'package:nebula_flutter/features/ai/data/smart_reply_service.dart';
import 'package:nebula_flutter/features/model_management/data/repositories/model_storage_repository.dart';

/// 不就绪的 Fake 引擎通道（与 smart_reply_service_test 同款，避免引入真实推理）。
class _FakeLlmEngineChannel extends LlmEngineChannel {
  @override
  bool get isReady => false;
}

class _FakeDetector extends PlatformCapabilityDetector {
  @override
  Future<int> getAvailableMemoryBytes() async => 8 * 1024 * 1024 * 1024;
}

/// 捕获型 Fake ModelManager：记录传入 [generateStream] 的 history（用于断言
/// chat template 应用），并按 [tokens] 产出固定 token 序列（绕过 LLM 非确定性）。
///
/// 直接继承 [ModelManager]，复用与 smart_reply_service_test.FakeModelManager
/// 一致的构造（双 FakeLlmEngineChannel + FakeDetector + ModelStorageRepository），
/// 仅额外保存 [lastHistory] 并允许覆盖输出 token。
class _CapturingFakeModelManager extends ModelManager {
  _CapturingFakeModelManager({this.tokens = '- 回复一\n- 回复二\n- 回复三'})
      : super(
          _FakeLlmEngineChannel(),
          _FakeLlmEngineChannel(),
          _FakeDetector(),
          ModelStorageRepository(),
        );

  /// 产出的固定 token 序列（需匹配回复模式 grammar：每条 "- " 开头）。
  final String tokens;

  /// 最近一次 generateStream 收到的消息列表（断言 chat template 应用的依据）。
  List<LlamaChatMessage>? lastHistory;

  @override
  Stream<String> generateStream(
    List<LlamaChatMessage> history, {
    int maxTokens = 256,
    double temp = 0.4,
    double penalty = 1.1,
    bool enableThinking = false,
    String? grammar,
  }) async* {
    lastHistory = history;
    yield tokens;
  }
}

/// 不过滤的 Fake OutputFilter（空词库退化为不过滤，避免依赖 assets 词库）。
class _FakeOutputFilter extends OutputFilter {
  @override
  Future<String> filter(String text) async => text;
}

void main() {
  group('QUAL-03 Golden：SmartReplyService 输出格式约束（Fake ModelManager 固定 token）', () {
    test('contextReply 生成 应 产出 2-3 条、每行非空、无编号、无解释、中文起始',
        () async {
      final mgr = _CapturingFakeModelManager();
      final svc = SmartReplyService(mgr, _FakeOutputFilter());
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

    test('inputPolish 生成 应 产出单条润色候选且非空', () async {
      final mgr = _CapturingFakeModelManager(
        tokens: '<R>周末一起去爬山怎么样？</R>',
      );
      final svc = SmartReplyService(mgr, _FakeOutputFilter());
      final all = await svc
          .generate(
            mode: ReplyMode.inputPolish,
            history: const [
              LlamaChatMessage.fromText(role: LlamaChatRole.user, text: '改下这句'),
            ],
            currentInput: '周末去爬山不',
            polishStyle: PolishStyle.formal,
            conversationId: 'g2',
          )
          .toList();
      final candidates = all.last.candidates;

      expect(candidates.length, 1);
      expect(candidates.first.text.trim(), isNotEmpty);
      expect(candidates.first.text, isNot(contains('注：')));
    });

    test('contextReply 生成 应 经 chat template 注入 system 格式指令', () async {
      final mgr = _CapturingFakeModelManager();
      final svc = SmartReplyService(mgr, _FakeOutputFilter());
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
      expect(mgr.lastHistory, isNotNull);
      expect(
        mgr.lastHistory!.any((m) => m.content.contains('建议')),
        isTrue,
      );
    });

    test('inputPolish + formal 生成 应 在消息中注入「正式」风格指令', () async {
      final mgr = _CapturingFakeModelManager(
        tokens: '<R>您好，请问有什么可以帮您。</R>',
      );
      final svc = SmartReplyService(mgr, _FakeOutputFilter());
      await svc
          .generate(
            mode: ReplyMode.inputPolish,
            history: const [
              LlamaChatMessage.fromText(role: LlamaChatRole.user, text: '改下这句'),
            ],
            currentInput: '你好',
            polishStyle: PolishStyle.formal,
            conversationId: 'g4',
          )
          .toList();

      expect(mgr.lastHistory, isNotNull);
      expect(
        mgr.lastHistory!.any((m) => m.content.contains('正式')),
        isTrue,
      );
    });

    test('敏感词候选 应 经 OutputFilter 打码（星号替换、原词不出现）', () async {
      // FakeManager 产出含敏感词的候选，注入带词库 OutputFilter 验证打码生效。
      final mgr = _CapturingFakeModelManager(
        tokens: '- 这是机密内容\n- 正常回复',
      );
      final svc = SmartReplyService(
        mgr,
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
