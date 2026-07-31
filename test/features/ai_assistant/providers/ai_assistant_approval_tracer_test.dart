import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:llamadart/llamadart.dart';
import 'package:nebula_flutter/core/services/llm/approval/approval_manager.dart';
import 'package:nebula_flutter/core/services/llm/core/skill_context_deps.dart'
    show AgentTracer;
import 'package:nebula_flutter/core/services/llm/llm_engine_channel.dart';
import 'package:nebula_flutter/core/services/llm/llm_providers.dart'
    show modelManagerProvider;
import 'package:nebula_flutter/core/services/llm/model_manager.dart';
import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/core/services/local/database_provider.dart';
import 'package:nebula_flutter/core/services/platform_capability/platform_capability_detector.dart';
import 'package:nebula_flutter/core/utils/providers.dart';
import 'package:nebula_flutter/features/ai/providers/smart_reply_service_provider.dart'
    show approvalManagerProvider;
import 'package:nebula_flutter/features/ai_assistant/data/models/ai_chat_state.dart';
import 'package:nebula_flutter/features/ai_assistant/providers/ai_assistant_notifier.dart';
import 'package:nebula_flutter/features/ai_assistant/providers/ai_assistant_tracer_provider.dart';
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart'
    show tokenManagerProvider;
import 'package:nebula_flutter/core/services/auth/token_manager.dart';
import 'package:nebula_flutter/features/model_management/data/repositories/model_storage_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// T11 专项测试：Approval 拦截 + AgentTracer 打点。
///
/// 复用 [ai_assistant_notifier_test.dart] 的 Fake 体系（不重复定义）。

class _FakeLlmEngineChannel extends LlmEngineChannel {
  _FakeLlmEngineChannel() : super();
}

class _FakeDetector extends PlatformCapabilityDetector {
  _FakeDetector() : super();
}

class _FakeModelManager extends ModelManager {
  _FakeModelManager()
      : super(
          _FakeLlmEngineChannel(),
          _FakeLlmEngineChannel(),
          _FakeDetector(),
          ModelStorageRepository(),
        );

  @override
  String? get loadedModelId => 'test-model';
  bool get isModelLoaded => true;
  @override
  Stream<String> generateStream(
    List<LlamaChatMessage> history, {
    int maxTokens = 256,
    double temp = 0.4,
    double penalty = 1.1,
    bool enableThinking = false,
    String? grammar,
  }) async* {
    yield '你好';
    await Future.delayed(const Duration(milliseconds: 60));
    yield '，世界';
    await Future.delayed(const Duration(milliseconds: 60));
  }
}

class _FakeTokenManager implements TokenManager {
  @override
  int? getCurrentUserId() => 0;
  bool get isAuthenticated => true;
  @override
  String? getToken() => 'fake';
  @override
  bool hasToken() => true;
  @override
  bool isTokenExpired() => false;
  @override
  Future<void> clearToken() async {}
  @override
  Future<void> saveToken(String t) async {}
  @override
  Future<void> saveUserId(int uid) async {}
}

/// 记录所有 trace 事件的 Tracer（测试断言用）。
class _RecordingTracer implements AgentTracer {
  final List<(String, Map<String, dynamic>?)> events = [];
  @override
  void trace(String event, {Map<String, dynamic>? data}) =>
      events.add((event, data));

  bool has(String prefix) => events.any((e) => e.$1.startsWith(prefix));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ProviderContainer container;
  late AppDatabase db;
  late _RecordingTracer tracer;

  Future<void> setUpContainer({
    required ApprovalManager approvalManager,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    tracer = _RecordingTracer();
    db = AppDatabase(NativeDatabase.memory());
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        tokenManagerProvider.overrideWithValue(_FakeTokenManager()),
        modelManagerProvider.overrideWithValue(_FakeModelManager()),
        sharedPreferencesProvider.overrideWithValue(prefs),
        approvalManagerProvider.overrideWithValue(approvalManager),
        aiAssistantTracerProvider.overrideWithValue(tracer),
      ],
    );
    // 等待 build() 内 seed/默认会话完成
    final notifier = container.read(aiAssistantNotifierProvider.notifier);
    await notifier.ready;
  }

  Future<void> waitReady([int maxMs = 2000]) async {
    final sw = Stopwatch()..start();
    while (sw.elapsedMilliseconds < maxMs) {
      final s = container.read(aiAssistantNotifierProvider);
      if (s is! AiRestoring) return;
      await Future.delayed(const Duration(milliseconds: 10));
    }
  }

  Future<void> waitReadyAgain([int maxMs = 2000]) async {
    final sw = Stopwatch()..start();
    while (sw.elapsedMilliseconds < maxMs) {
      final s = container.read(aiAssistantNotifierProvider);
      if (s is AiReady) return;
      await Future.delayed(const Duration(milliseconds: 10));
    }
  }

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  group('T11 Approval 拦截', () {
    test('用户拒绝审批 → 回到就绪态，不生成 assistant 消息', () async {
      SharedPreferences.setMockInitialValues({});
      // dialogHandler 返回拒绝（不弹窗，直接拒绝）
      final mgr = ApprovalManager(
        dialogHandler: (_) async => const ApprovalRejected(),
      );
      await setUpContainer(approvalManager: mgr);
      await waitReady();

      final notifier = container.read(aiAssistantNotifierProvider.notifier);
      await notifier.sendMessage('你好');
      // sendMessage 内部走 approval → rejected → 立即回到 AiReady
      await waitReadyAgain();

      final s = container.read(aiAssistantNotifierProvider);
      expect(s, isA<AiReady>(), reason: '拒绝后回到就绪态');
      expect(tracer.has('assistant_llm.approve.rejected'), isTrue,
          reason: '应记录审批拒绝事件');
      expect(tracer.has('assistant_llm.generate.start'), isFalse,
          reason: '拒绝后不应进入生成');
      // 拒绝后不应进入生成态（无 assistant 气泡）
      expect(s is AiGenerating, isFalse);
    });

    test('信任模式 → 审批通过，正常生成并落库', () async {
      SharedPreferences.setMockInitialValues({});
      await setUpContainer(
        approvalManager: ApprovalManager(trustAll: true),
      );
      await waitReady();

      final notifier = container.read(aiAssistantNotifierProvider.notifier);
      await notifier.sendMessage('你好');
      // 等待生成完成（回到 AiReady 且 messages 增长）
      final sw = Stopwatch()..start();
      while (sw.elapsedMilliseconds < 2000) {
        final s = container.read(aiAssistantNotifierProvider);
        if (s is AiReady && s.messages.length >= 2) break;
        await Future.delayed(const Duration(milliseconds: 10));
      }

      final s = container.read(aiAssistantNotifierProvider);
      expect(s, isA<AiReady>());
      expect((s as AiReady).messages.length, greaterThanOrEqualTo(2),
          reason: '信任模式应通过审批并生成 assistant 消息');
      expect(tracer.has('assistant_llm.approve.granted'), isTrue);
      expect(tracer.has('assistant_llm.generate.done'), isTrue);
    });

    test('Tracer 记录生成链路事件', () async {
      SharedPreferences.setMockInitialValues({});
      await setUpContainer(
        approvalManager: ApprovalManager(trustAll: true),
      );
      await waitReady();

      final notifier = container.read(aiAssistantNotifierProvider.notifier);
      await notifier.sendMessage('你好');
      await waitReadyAgain();

      expect(tracer.has('assistant_llm.approve.start'), isTrue);
      expect(tracer.has('assistant_llm.approve.granted'), isTrue);
      expect(tracer.has('assistant_llm.generate.start'), isTrue);
      expect(tracer.has('assistant_llm.generate.done'), isTrue);
    });
  });
}
