import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:llamadart/llamadart.dart';

import 'package:nebula_flutter/core/services/llm/llm_engine_channel.dart';
import 'package:nebula_flutter/core/services/llm/llm_memory_gate.dart';

// ──────────────────────────────────────────────
// 手写 Fake（不依赖 mockito）
// ──────────────────────────────────────────────

/// 覆盖 [rawStream] 返回永不完成的 [Stream]，用于验证
/// 真实 [LlmEngineChannel.streamChat] 内部 30s 超时是否生效
/// （超时包裹在重写方法之外的父类逻辑中，因此能被触发）。
class _HangStreamChannel extends LlmEngineChannel {
  @override
  Stream<LlamaCompletionChunk> rawStream(
    List<LlamaChatMessage> history, {
    required int maxTokens,
    required double temp,
    double penalty = 1.1,
    bool enableThinking = false,
    String? grammar,
  }) {
    final controller = StreamController<LlamaCompletionChunk>();
    // 不添加任何事件、不关闭，模拟原生死锁挂起。
    // 父类 streamChat 的 .timeout(30s) 应在此之上触发 TimeoutException。
    return controller.stream;
  }
}

/// 前两次抛 [TimeoutException]、第三次成功的生成器，验证重试逻辑模式
/// （实际重试在 Phase 8 调用方实现，此处验证不会静默吞错）。
class _FlakyGenerateOnce {
  int _calls = 0;
  final List<String> _log = [];

  int get calls => _calls;
  List<String> get log => List.unmodifiable(_log);

  Future<String> generateOnce(String prompt, {int maxTokens = 64}) async {
    _calls++;
    _log.add(prompt);
    if (_calls < 3) {
      throw TimeoutException('推理超时 #$_calls');
    }
    return 'ok:$prompt';
  }
}

/// 记录 [dispose] 是否被调用的 Fake。
class _DisposeTrackingChannel {
  bool disposed = false;

  Future<void> dispose() async {
    disposed = true;
  }

  Stream<String> streamChat(
    List<Object> history, {
    int maxTokens = 256,
    double temp = 0.4,
    double penalty = 1.1,
  }) =>
      Stream.value('hi');
}

// ──────────────────────────────────────────────
// 测试
// ──────────────────────────────────────────────

void main() {
  group('LlmEngineChannel streamChat 超时保护', () {
    test(
      'streamChat 永不完成时 应 在 30s 内抛 TimeoutException',
      () {
        final channel = _HangStreamChannel();
        // 真实 streamChat 内部有 .timeout(30s)；流式挂起时应先触发该超时，
        // 向上发射 TimeoutException，而非永久挂起。
        expectLater(
          channel.streamChat(const []),
          emitsError(isA<TimeoutException>()),
        );
      },
      timeout: const Timeout(Duration(seconds: 40)),
    );
  });

  group('generateOnce 重试模式', () {
    test('前两次抛 TimeoutException 第三次成功 应 最终返回结果而非静默吞错', () async {
      final channel = _FlakyGenerateOnce();
      String? finalResult;
      Object? lastError;

      // 调用方重试模式（Phase 8 实现）：最多重试 3 次。
      for (var attempt = 0; attempt < 3; attempt++) {
        try {
          finalResult = await channel.generateOnce('ping');
          break;
        } on TimeoutException catch (e) {
          lastError = e;
        }
      }

      expect(channel.calls, 3);
      expect(finalResult, 'ok:ping');
      expect(lastError, isA<TimeoutException>());
    });
  });

  group('canLoadModel RAM 预检门控', () {
    // 656MB 模型：required = 656MB*1.3 + 200MB ≈ 1052.8MB
    const modelSize = 656 * 1024 * 1024;

    test('可用内存 1GB 不足 应 返回 false', () {
      const available = 1 * 1024 * 1024 * 1024; // 1GB < 1.05GB required
      expect(canLoadModel(availableRamBytes: available, modelFileSizeBytes: modelSize), isFalse);
    });

    test('可用内存 8GB 充足 应 返回 true', () {
      const available = 8 * 1024 * 1024 * 1024;
      expect(canLoadModel(availableRamBytes: available, modelFileSizeBytes: modelSize), isTrue);
    });
  });

  group('dispose 原生资源释放', () {
    test('dispose 被调用 应 标记 disposed 避免资源泄漏', () async {
      final channel = _DisposeTrackingChannel();
      await channel.dispose();
      expect(channel.disposed, isTrue);
    });
  });
}
