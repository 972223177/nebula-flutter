import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:llamadart/llamadart.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:nebula_flutter/core/services/llm/llm_engine_channel.dart';
import 'package:nebula_flutter/core/services/llm/llm_providers.dart';
import 'package:nebula_flutter/core/services/llm/model_manager.dart';
import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/core/services/local/database_provider.dart';
import 'package:nebula_flutter/core/services/platform_capability/platform_capability_detector.dart';
import 'package:nebula_flutter/core/utils/providers.dart';
import 'package:nebula_flutter/features/ai_assistant/data/models/ai_chat_state.dart';
import 'package:nebula_flutter/features/ai_assistant/data/models/ai_message.dart';
import 'package:nebula_flutter/features/ai_assistant/data/repositories/ai_chat_history_repo.dart';
import 'package:nebula_flutter/features/ai_assistant/providers/ai_assistant_notifier.dart';
import 'package:nebula_flutter/features/ai_assistant/providers/ai_assistant_partial_text_provider.dart';
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart'
    show tokenManagerProvider;
import 'package:nebula_flutter/features/model_management/data/repositories/model_storage_repository.dart';
import 'package:nebula_flutter/core/services/auth/token_manager.dart';

// ── Fakes（不引入 mockito，手动 Fake） ──

class _FakeChannel extends LlmEngineChannel {
  @override
  bool get isReady => true;
}

class _FakeDetector extends PlatformCapabilityDetector {
  @override
  Future<int> getAvailableMemoryBytes() async => 8 * 1024 * 1024 * 1024;
}

/// 推理流只吐空白的 Fake ModelManager（用于验证 U1 空回复边界）。
class _EmptyModelManager extends ModelManager {
  _EmptyModelManager()
      : super(
          _FakeChannel(),
          _FakeChannel(),
          _FakeDetector(),
          ModelStorageRepository(),
        );

  final ValueNotifier<ModelLoadStatus> _st =
      ValueNotifier<ModelLoadStatus>(const ModelLoadStatusReady());
  @override
  ValueNotifier<ModelLoadStatus> get status => _st;
  @override
  bool get isReady => true;
  @override
  String? get loadedModelId => 'minicpm5';

  @override
  Stream<String> generateStream(
    List<LlamaChatMessage> history, {
    int maxTokens = 256,
    double temp = 0.4,
    double penalty = 1.1,
    bool enableThinking = false,
    String? grammar,
  }) {
    // 只发空串后关闭：模拟模型吐空白 / 首个 chunk 前被 cancel 的空结果。
    final ctrl = StreamController<String>();
    ctrl.onListen = () {
      ctrl.add('');
      Future.delayed(const Duration(milliseconds: 10), () {
        if (!ctrl.isClosed) ctrl.close();
      });
    };
    return ctrl.stream;
  }

  @override
  void cancelChat() {
    _controller?.close();
    _controller = null;
  }

  StreamController<String>? _controller;

  @override
  void dispose() {}
}

/// 隔离测试用的假 TokenManager：固定返回 uid=100（与 chat_notifier_test 同构）。
class _FakeTokenManager implements TokenManager {
  @override
  int? getCurrentUserId() => 0;
  @override
  String? getToken() => 'fake';
  @override
  bool hasToken() => true;
  @override
  bool isTokenExpired() => false;
  @override
  Future<void> saveToken(String t) async {}
  @override
  Future<void> clearToken() async {}
  @override
  Future<void> saveUserId(int uid) async {}
}

AiChatHistoryRepo _repo(ProviderContainer c) =>
    AiChatHistoryRepo(c.read(aiAssistantMessagesDaoProvider), '0');

void main() {
  late ProviderContainer container;
  late SharedPreferences prefs;
  late _EmptyModelManager fakeManager;
  late ProviderSubscription<AiAssistantNotifier> sub;
  late ProviderSubscription<String> partialSub;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  setUp(() {
    fakeManager = _EmptyModelManager();
    final db = AppDatabase(NativeDatabase.memory());
    container = ProviderContainer(overrides: [
      modelManagerProvider.overrideWithValue(fakeManager),
      aiAssistantMessagesDaoProvider
          .overrideWithValue(db.aiAssistantMessagesDao),
      sharedPreferencesProvider.overrideWithValue(prefs),
      tokenManagerProvider.overrideWithValue(_FakeTokenManager()),
    ]);
    sub = container.listen(aiAssistantNotifierProvider.notifier, (_, _) {});
    partialSub =
        container.listen(aiAssistantPartialTextProvider, (_, _) {});
  });

  tearDown(() {
    partialSub.close();
    sub.close();
    container.dispose();
  });

  Future<void> waitReady(ProviderContainer c) async {
    for (var i = 0; i < 200; i++) {
      if (c.read(aiAssistantNotifierProvider) is! AiRestoring) return;
      await Future.delayed(Duration.zero);
    }
  }

  group('U1 空回复不应静默（边界）', () {
    test('推理结果为空应 不落库 assistant 消息且回到 AiReady（由提示代替）',
        () async {
      final notifier = sub.read();
      await waitReady(container);

      await notifier.sendMessage('你好');

      // U1：空结果不应 silently 落库一条「空白」助手消息，也不卡在生成态。
      // （实际顶部轻提示由 TopNotification 在 App 启动时注入容器后生效，
      // 单测环境无容器，showInfo 为 no-op，此处只验证「无助手消息 + 回到就绪」。）
      expect(container.read(aiAssistantNotifierProvider), isA<AiReady>());
      final msgs = await _repo(container).loadAll();
      // 仅用户消息落库，助手侧无空白/空消息写入
      expect(msgs.where((m) => m.role == AiMessageRole.user).length, 1);
      expect(msgs.where((m) => m.role == AiMessageRole.assistant).isEmpty,
          isTrue);
    });
  });
}
