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
  test('generate 发射含 2-3 条候选的流（contextReply）', () async {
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

  // 输入润色（<R>/<NONE> 标签解析）已迁移至 PolishSkill（Schema 驱动），
  // 相关场景（skip / 残留标签清除 / 风格切换）见
  // test/features/ai/skill/polish_skill_test.dart，不在本文件覆盖。
}
