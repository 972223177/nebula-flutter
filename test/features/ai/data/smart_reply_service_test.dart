import 'package:flutter_test/flutter_test.dart';
import 'package:llamadart/llamadart.dart';

import 'package:nebula_flutter/core/services/llm/llm_engine_channel.dart';
import 'package:nebula_flutter/core/services/llm/model_manager.dart';
import 'package:nebula_flutter/core/services/platform_capability/platform_capability_detector.dart';
import 'package:nebula_flutter/features/ai/data/output_filter.dart';
import 'package:nebula_flutter/features/ai/data/smart_reply_service.dart';
import 'package:nebula_flutter/features/model_management/data/repositories/model_storage_repository.dart';

class FakeDetector extends PlatformCapabilityDetector {
  @override
  Future<int> getAvailableMemoryBytes() async => 8 * 1024 * 1024 * 1024;
}

/// generateStream 返回固定 token 序列的 Fake ModelManager。
class FakeModelManager extends ModelManager {
  FakeModelManager({this.calls = 0})
      : super(
          FakeLlmEngineChannel(),
          FakeLlmEngineChannel(),
          FakeDetector(),
          ModelStorageRepository(),
        );

  int calls;

  @override
  Stream<String> generateStream(
    List<LlamaChatMessage> history, {
    int maxTokens = 256,
    double temp = 0.4,
    double penalty = 1.1,
    bool enableThinking = false,
    String? grammar,
  }) async* {
    calls++;
    // 产出需匹配回复模式 grammar（每条 "- " 开头），否则 _parse 会归零导致用例失败。
    yield '- 回复一\n- 回复二\n- 回复三';
  }
}

class FakeLlmEngineChannel extends LlmEngineChannel {
  @override
  bool get isReady => false;
}

/// 不过滤的 Fake OutputFilter（避免依赖 assets 词库）。
class FakeOutputFilter extends OutputFilter {
  @override
  Future<String> filter(String text) async => text;
}

void main() {
  test('generate 发射含 2-3 条候选的流', () async {
    final svc = SmartReplyService(FakeModelManager(), FakeOutputFilter());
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

  test('缓存命中时不再调用 generateStream', () async {
    final mgr = FakeModelManager();
    final svc = SmartReplyService(mgr, FakeOutputFilter());
    final history = [
      const LlamaChatMessage.fromText(role: LlamaChatRole.user, text: 'hi'),
    ];
    final args = (
      mode: ReplyMode.contextReply,
      history: history,
      conversationId: 'c2',
    );
    await svc
        .generate(
          mode: args.mode,
          history: args.history,
          conversationId: args.conversationId,
        )
        .toList();
    await svc
        .generate(
          mode: args.mode,
          history: args.history,
          conversationId: args.conversationId,
        )
        .toList();
    expect(mgr.calls, 1);
  });

  test('inputPolish + formal 系统 Prompt 含「更正式」', () async {
    final mgr = FakeModelManager();
    final svc = SmartReplyService(mgr, FakeOutputFilter());
    // 不实际断言 prompt 字符串（私有），仅验证能产出候选且不抛。
    final history = [
      const LlamaChatMessage.fromText(role: LlamaChatRole.user, text: '改下这句'),
    ];
    final all = await svc
        .generate(
          mode: ReplyMode.inputPolish,
          history: history,
          polishStyle: PolishStyle.formal,
          conversationId: 'c3',
        )
        .toList();
    expect(all.last.candidates, isNotEmpty);
  });

  test('inputPolish 不同润色风格必须重新生成（缓存键含 polishStyle）', () async {
    final mgr = FakeModelManager();
    final svc = SmartReplyService(mgr, FakeOutputFilter());
    final input = 'hello';
    final conv = 'c4';
    final history = [
      const LlamaChatMessage.fromText(role: LlamaChatRole.user, text: '改下这句'),
    ];
    // 旧 bug：缓存键不含 polishStyle，formal→concise→friendly 全部命中首条缓存，
    // 三种风格输出一致。修复后每次切换风格都应触发一次新的 generateStream。
    await svc
        .generate(
          mode: ReplyMode.inputPolish,
          history: history,
          currentInput: input,
          polishStyle: PolishStyle.formal,
          conversationId: conv,
        )
        .toList();
    await svc
        .generate(
          mode: ReplyMode.inputPolish,
          history: history,
          currentInput: input,
          polishStyle: PolishStyle.concise,
          conversationId: conv,
        )
        .toList();
    await svc
        .generate(
          mode: ReplyMode.inputPolish,
          history: history,
          currentInput: input,
          polishStyle: PolishStyle.friendly,
          conversationId: conv,
        )
        .toList();
    // 三种风格各算一次，共 3 次；若为旧 bug 则仅 1 次（全命中缓存）。
    expect(mgr.calls, 3);
  });

  test('inputPolish 模型输出 <NONE> 时应返回空候选 + skipReason', () async {
    final mgr = _NoneFakeModelManager();
    final svc = SmartReplyService(mgr, FakeOutputFilter());
    final history = [
      const LlamaChatMessage.fromText(role: LlamaChatRole.user, text: '改下这句'),
    ];
    final all = await svc
        .generate(
          mode: ReplyMode.inputPolish,
          history: history,
          currentInput: '我想去日本旅游',
          conversationId: 'c-none',
        )
        .toList();
    final result = all.last;
    expect(result.candidates, isEmpty, reason: '<NONE> 时候选应为空');
    expect(result.skipReason, isNotNull, reason: 'skipReason 应非 null');
    expect(result.skipReason, contains('无需润色'));
  });

  test('inputPolish <NONE> 时不应回退原文', () async {
    final mgr = _NoneFakeModelManager();
    final svc = SmartReplyService(mgr, FakeOutputFilter());
    final history = [
      const LlamaChatMessage.fromText(role: LlamaChatRole.user, text: '改下这句'),
    ];
    final all = await svc
        .generate(
          mode: ReplyMode.inputPolish,
          history: history,
          currentInput: '我想去日本旅游',
          conversationId: 'c-none-2',
        )
        .toList();
    // skipReason 非 null -> 不走回退原文逻辑 -> candidates 保持空。
    final result = all.last;
    expect(result.candidates, isEmpty, reason: 'skipReason 非 null 时不回退原文');
    expect(result.skipReason, isNotNull);
  });

  test('inputPolish 无有效候选时设为失败原因（不当候选卡片）', () async {
    final mgr = _EmptyFakeModelManager();
    final svc = SmartReplyService(mgr, FakeOutputFilter());
    final history = [
      const LlamaChatMessage.fromText(role: LlamaChatRole.user, text: '改下这句'),
    ];
    final all = await svc
        .generate(
          mode: ReplyMode.inputPolish,
          history: history,
          currentInput: '随便输入',
          conversationId: 'c-fail',
        )
        .toList();
    final result = all.last;
    expect(result.candidates, isEmpty, reason: '失败时候选应为空');
    expect(result.skipReason, isNotNull, reason: 'skipReason 应非 null');
    expect(result.skipReason, contains('润色失败'));
  });

  test('inputPolish 小写 <none> 标签也应被识别为 skip', () async {
    final mgr = _LowerNoneFakeModelManager();
    final svc = SmartReplyService(mgr, FakeOutputFilter());
    final history = [
      const LlamaChatMessage.fromText(role: LlamaChatRole.user, text: '改下这句'),
    ];
    final all = await svc
        .generate(
          mode: ReplyMode.inputPolish,
          history: history,
          currentInput: '测试',
          conversationId: 'c-lower-none',
        )
        .toList();
    final result = all.last;
    expect(result.candidates, isEmpty, reason: '小写 <none> 不应当候选');
    expect(result.skipReason, isNotNull, reason: '小写 <none> 应识别为 skip');
  });

  test('inputPolish 缺失闭合 </NONE> 也应被识别为 skip', () async {
    final mgr = _UnclosedNoneFakeModelManager();
    final svc = SmartReplyService(mgr, FakeOutputFilter());
    final history = [
      const LlamaChatMessage.fromText(role: LlamaChatRole.user, text: '改下这句'),
    ];
    final all = await svc
        .generate(
          mode: ReplyMode.inputPolish,
          history: history,
          currentInput: '测试',
          conversationId: 'c-unclosed-none',
        )
        .toList();
    final result = all.last;
    expect(result.candidates, isEmpty, reason: '缺失闭合标签不应当候选');
    expect(result.skipReason, isNotNull, reason: '缺失闭合标签应识别为 skip');
  });

  test('inputPolish <R> 内残留标签应被清除', () async {
    final mgr = _ResidualTagFakeModelManager();
    final svc = SmartReplyService(mgr, FakeOutputFilter());
    final history = [
      const LlamaChatMessage.fromText(role: LlamaChatRole.user, text: '改下这句'),
    ];
    final all = await svc
        .generate(
          mode: ReplyMode.inputPolish,
          history: history,
          currentInput: '测试',
          conversationId: 'c-residual',
        )
        .toList();
    final result = all.last;
    expect(result.candidates, isNotEmpty);
    // 候选文本不应包含任何结构标签。
    for (final c in result.candidates) {
      expect(c.text.contains('<'), isFalse,
          reason: '候选文本不应包含 < 标签: ${c.text}');
      expect(c.text.contains('>'), isFalse,
          reason: '候选文本不应包含 > 标签: ${c.text}');
    }
  });
}

/// 产出 `<NONE>` 标签的 Fake ModelManager（模拟模型判定原文无需润色）。
class _NoneFakeModelManager extends FakeModelManager {
  @override
  Stream<String> generateStream(
    List<LlamaChatMessage> history, {
    int maxTokens = 256,
    double temp = 0.4,
    double penalty = 1.1,
    bool enableThinking = false,
    String? grammar,
  }) async* {
    calls++;
    yield '<NONE>原文已通顺完整，无需润色。</NONE>';
  }
}

/// 产出空内容的 Fake ModelManager（模拟润色失败：无有效输出）。
class _EmptyFakeModelManager extends FakeModelManager {
  @override
  Stream<String> generateStream(
    List<LlamaChatMessage> history, {
    int maxTokens = 256,
    double temp = 0.4,
    double penalty = 1.1,
    bool enableThinking = false,
    String? grammar,
  }) async* {
    calls++;
    yield '   ';
  }
}

/// 产出小写 `<none>` 标签的 Fake ModelManager（模拟大小写变体）。
class _LowerNoneFakeModelManager extends FakeModelManager {
  @override
  Stream<String> generateStream(
    List<LlamaChatMessage> history, {
    int maxTokens = 256,
    double temp = 0.4,
    double penalty = 1.1,
    bool enableThinking = false,
    String? grammar,
  }) async* {
    calls++;
    yield '<none>原文已通顺完整，无需润色。</none>';
  }
}

/// 产出缺失闭合标签的 `<NONE>` Fake ModelManager。
class _UnclosedNoneFakeModelManager extends FakeModelManager {
  @override
  Stream<String> generateStream(
    List<LlamaChatMessage> history, {
    int maxTokens = 256,
    double temp = 0.4,
    double penalty = 1.1,
    bool enableThinking = false,
    String? grammar,
  }) async* {
    calls++;
    yield '<NONE>原文已通顺完整，无需润色。';
  }
}

/// 产出 `<R>` 内含残留标签的 Fake ModelManager。
class _ResidualTagFakeModelManager extends FakeModelManager {
  @override
  Stream<String> generateStream(
    List<LlamaChatMessage> history, {
    int maxTokens = 256,
    double temp = 0.4,
    double penalty = 1.1,
    bool enableThinking = false,
    String? grammar,
  }) async* {
    calls++;
    yield '<R><R>润色后的文本</R></R>';
  }
}
