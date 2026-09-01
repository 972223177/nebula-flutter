/// LlmEngineChannel「already in progress」有界重试回归测试。
///
/// 根因（2026-09-01）：llamadart llama.cpp 后端的生成占用锁在取消后**异步释放**
/// （worker 观察到取消标志并回终端响应才清锁），取消后的释放窗口内启动新生成
/// 会立即报 `StateError('llama.cpp generation is already in progress.')`——
/// 多轮发送「上一轮抢占后立刻启新」必现。channel 层对该错误做有界重试。
///
/// 覆盖：
/// - 首帧撞锁 → 自动重试后成功出流（不把错误透给业务层）；
/// - 连续撞锁超过上限 → 透传错误（有界，不无界等待）；
/// - 非撞锁错误 → 直接透传（不误重试）。
///
/// 注意：用**纯 `test()`（真实事件循环）+ 注入短重试间隔**，避免
/// testWidgets 假时钟与流微任务投递互相卡死（曾导致测试整体挂起）。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:llamadart/llamadart.dart';

import 'package:nebula_flutter/core/services/llm/llm_engine_channel.dart';

/// 可控引擎通道：前 [busyCount] 次 `rawStream` 返回「already in progress」错误流，
/// 之后返回正常 chunk 流。复刻「native 锁未释放窗口」。注入短重试间隔加速测试。
class _BusyThenOkChannel extends LlmEngineChannel {
  _BusyThenOkChannel({
    required this.busyCount,
    super.busyRetryMax = 3,
  }) : super(
          busyRetryDelay: const Duration(milliseconds: 10),
        );

  final int busyCount;
  int createCalls = 0;

  @override
  Stream<LlamaCompletionChunk> rawStream(
    List<LlamaChatMessage> history, {
    required int maxTokens,
    required double temp,
    double penalty = 1.1,
    bool enableThinking = false,
    String? grammar,
  }) {
    createCalls++;
    if (createCalls <= busyCount) {
      // 生产真实形态（2026-09-01 真机）：llamadart 把后端 StateError 包装成
      // `LlamaException: Generation failed (Bad state: ...already in progress.)`
      // ——按类型匹配 StateError 会漏判，必须按消息内容匹配。
      return Stream<LlamaCompletionChunk>.error(
        StateError('Generation failed '
            '(Bad state: llama.cpp generation is already in progress.)'),
      );
    }
    return Stream.value(
      LlamaCompletionChunk(
        id: 't1',
        object: 'chat.completion.chunk',
        created: 0,
        model: 'm',
        choices: [
          LlamaCompletionChunkChoice(
            index: 0,
            delta: LlamaCompletionChunkDelta(content: '你好'),
          ),
        ],
      ),
    );
  }
}

/// 恒返回普通错误流的通道（非撞锁错误不应重试）。
class _PlainErrorChannel extends LlmEngineChannel {
  _PlainErrorChannel()
      : super(
          busyRetryDelay: const Duration(milliseconds: 10),
        );

  @override
  Stream<LlamaCompletionChunk> rawStream(
    List<LlamaChatMessage> history, {
    required int maxTokens,
    required double temp,
    double penalty = 1.1,
    bool enableThinking = false,
    String? grammar,
  }) {
    return Stream<LlamaCompletionChunk>.error(StateError('模型引擎挂了'));
  }
}

final List<LlamaChatMessage> _msgs = const [];

void main() {
  test('首帧撞锁应 自动重试后成功出流（不透传撞锁错误）', () async {
    final channel = _BusyThenOkChannel(busyCount: 1);
    await expectLater(
      channel.streamChat(_msgs).toList().timeout(const Duration(seconds: 5)),
      completion(['你好']),
    );
    expect(channel.createCalls, 2, reason: '撞锁一次后重试成功');
  });

  test('连续撞锁超过上限应 透传错误（有界不无界等待）', () async {
    // 注入 busyRetryMax=3：第 1 次撞锁 + 3 次重试，之后透传错误。
    final channel = _BusyThenOkChannel(busyCount: 99, busyRetryMax: 3);
    await expectLater(
      channel.streamChat(_msgs).toList().timeout(const Duration(seconds: 5)),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('already in progress'),
        ),
      ),
    );
    expect(channel.createCalls, 4, reason: '1 次撞锁 + 3 次重试');
  });

  test('包装形态的撞锁错误（Generation failed ...already in progress）应 重试',
      () async {
    // 覆盖 llamadart 把后端 StateError 包装成 LlamaException 的真实形态——
    // 旧实现按 `e is StateError` 匹配会漏判，重试失效（真机「介绍你自己」必现）。
    final channel = _BusyThenOkChannel(busyCount: 1);
    await expectLater(
      channel.streamChat(_msgs).toList().timeout(const Duration(seconds: 5)),
      completion(['你好']),
    );
    expect(channel.createCalls, 2, reason: '包装形态撞锁也应重试后成功');
  });

  test('非撞锁错误应 直接透传不重试', () async {
    final channel = _PlainErrorChannel();
    await expectLater(
      channel.streamChat(_msgs).toList().timeout(const Duration(seconds: 5)),
      throwsA(isA<StateError>().having((e) => e.message, 'message', '模型引擎挂了')),
    );
  });
}
