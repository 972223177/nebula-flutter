import 'dart:async';
import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:llamadart/llamadart.dart';
import 'package:nebula_flutter/core/services/llm/llm_engine_channel.dart';
import 'package:nebula_flutter/core/services/llm/llm_providers.dart';
import 'package:nebula_flutter/core/services/llm/model_manager.dart';
import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/core/services/local/database_provider.dart';
import 'package:nebula_flutter/core/services/platform_capability/platform_capability_detector.dart';
import 'package:nebula_flutter/features/ai_assistant/data/models/ai_chat_state.dart';
import 'package:nebula_flutter/features/ai_assistant/data/models/character_role.dart';
import 'package:nebula_flutter/features/ai_assistant/providers/ai_assistant_notifier.dart';
import 'package:nebula_flutter/features/ai_assistant/providers/ai_assistant_partial_text_provider.dart';
import 'package:nebula_flutter/features/model_management/data/models/model_info.dart';
import 'package:nebula_flutter/features/model_management/data/repositories/model_scanner.dart';
import 'package:nebula_flutter/features/model_management/data/repositories/model_storage_repository.dart';
import 'package:nebula_flutter/features/model_management/providers/model_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:nebula_flutter/core/utils/providers.dart';
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart'
    show tokenManagerProvider;
import 'package:nebula_flutter/core/services/auth/token_manager.dart';

// ── Fakes（手动 Fake，不引入 mockito） ──

/// 隔离测试用的假 TokenManager：固定返回 uid=0（与 notifier_test 同构）。
class _FakeTokenManager implements TokenManager {
  @override
  int? getCurrentUserId() => 0;
  @override
  String? getToken() => 'fake';
  @override
  bool hasToken() => true;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeChannel extends LlmEngineChannel {
  @override
  bool get isReady => true;
}

class _FakeDetector extends PlatformCapabilityDetector {
  @override
  Future<int> getAvailableMemoryBytes() async => 8 * 1024 * 1024 * 1024;
}

/// 直接返回给定扫描态的 [ModelScanNotifier] 假实现（绕过真实目录扫描）。
class _FakeScanNotifier extends ModelScanNotifier {
  final ModelScanState _state;
  _FakeScanNotifier(this._state);
  @override
  ModelScanState build() => _state;
}

/// 默认模型指向用户自带 GGUF（非 [kModelScopeModels] id）的 ModelProvider 假实现。
class _FakeCustomModelProvider extends ModelProvider {
  @override
  ModelProviderState build() => const ModelProviderReady(
        aiEnabled: true,
        defaultModelId: 'my-custom',
        downloadedIds: ['my-custom'],
      );

  @override
  Future<String> getDefaultModelId() async => 'my-custom';
}

/// 记录 [load] 入参（id / contextSize）的 Fake ModelManager。
///
/// 初始未就绪，[load] 调用后变为就绪——用于验证 [_ensureChatLoaded]
/// 解析到的模型 id 与加载窗口（X2：应以角色 maxTokens 为准）。
class _RecordingManager extends ModelManager {
  _RecordingManager()
      : super(_FakeChannel(), _FakeChannel(), _FakeDetector(),
            ModelStorageRepository());

  final ValueNotifier<ModelLoadStatus> _st =
      ValueNotifier<ModelLoadStatus>(const ModelLoadStatusLoading());
  @override
  ValueNotifier<ModelLoadStatus> get status => _st;

  bool _ready = false;
  @override
  bool get isReady => _ready;

  String? loadedId;
  int? loadedContextSize;

  @override
  Future<void> load(
    ModelInfo model, {
    required ModelSlot slot,
    int contextSize = 2048,
  }) async {
    loadedId = model.id;
    loadedContextSize = contextSize;
    _ready = true;
    _st.value = const ModelLoadStatusReady();
  }

  @override
  Future<void> whenChatReady() async {}

  @override
  void cancelChat() {}

  @override
  Stream<String> generateStream(
    List<LlamaChatMessage> history, {
    int maxTokens = 256,
    double temp = 0.4,
    double penalty = 1.1,
    bool enableThinking = false,
    String? grammar,
  }) {
    return const Stream<String>.empty();
  }

  @override
  void dispose() {}
}

/// 文件字节数兜底的 [ModelStorageRepository] 假实现。
class _FakeStorage extends ModelStorageRepository {
  final int bytes;
  _FakeStorage(this.bytes);
  @override
  Future<int> sizeBytesForId(String id) async => bytes;
}

void main() {
  late SharedPreferences prefs;

  // 种子数据：当前角色为自定义（maxTokens=1024），默认模型指向自定义 GGUF。
  // 同一 isolate 内 SharedPreferences 为单例，统一在此播种，供全部用例复用。
  setUpAll(() async {
    final custom = const CharacterRole(
      id: 'custom_char',
      name: '测试角色',
      icon: '🤖',
      description: 'd',
      systemPrompt: 'p',
      maxTokens: 1024,
    );
    SharedPreferences.setMockInitialValues({
      'ai_assistant_characters': jsonEncode([custom.toJson()]),
      'ai_assistant_current_character_id': 'custom_char',
      'ai_model_config': jsonEncode({'defaultModelId': 'my-custom'}),
    });
    prefs = await SharedPreferences.getInstance();
  });

  // 把 free function 包进 Provider，借真实 Ref 调用（避免直接传 ProviderContainer）。
  Provider<Future<ModelInfo>> resolveProvider(String id) =>
      Provider<Future<ModelInfo>>((ref) => resolveChatModelInfo(ref, id));

  group('resolveChatModelInfo（C1 自定义默认模型可达性）', () {
    test('预置 id 应 直接命中 kModelScopeModels', () async {
      final c = ProviderContainer(overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        tokenManagerProvider.overrideWithValue(_FakeTokenManager()),
      ]);
      final result = await c.read(resolveProvider('qwen3'));
      expect(result.id, 'qwen3');
      expect(result.sizeBytes, greaterThan(0));
      c.dispose();
    });

    test('自定义 GGUF id 应 命中扫描结果（取真实 size/quant）', () async {
      final scan = const ModelScanDone([
        ScannedModel(
          id: 'my-custom',
          fileName: 'MyCustom.gguf',
          sizeBytes: 500 * 1024 * 1024,
          sha256: 'deadbeef',
          quant: 'Q4_K_M',
        ),
      ]);
      final c = ProviderContainer(overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        tokenManagerProvider.overrideWithValue(_FakeTokenManager()),
        modelStorageRepositoryProvider.overrideWithValue(_FakeStorage(0)),
        modelScanNotifierProvider.overrideWith(() => _FakeScanNotifier(scan)),
      ]);
      final result = await c.read(resolveProvider('my-custom'));
      expect(result.id, 'my-custom');
      expect(result.name, 'MyCustom.gguf');
      expect(result.sizeBytes, 500 * 1024 * 1024);
      expect(result.quant, 'Q4_K_M');
      expect(result.isEmbedding, isFalse);
      c.dispose();
    });

    test('未知 id 且扫描未覆盖 应 按文件字节数兜底（不再返回 null）', () async {
      final c = ProviderContainer(overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        tokenManagerProvider.overrideWithValue(_FakeTokenManager()),
        modelScanNotifierProvider
            .overrideWith(() => _FakeScanNotifier(const ModelScanDone([]))),
        modelStorageRepositoryProvider.overrideWithValue(_FakeStorage(123)),
      ]);
      final result = await c.read(resolveProvider('totally-unknown'));
      expect(result.id, 'totally-unknown');
      expect(result.sizeBytes, 123);
      c.dispose();
    });
  });

  group('AiAssistantNotifier 加载窗口对齐角色（X2 + C1 集成）', () {
    test('默认模型为自定义 GGUF 时 _ensureChatLoaded 应 命中扫描模型，'
        '且 contextSize 等于当前角色 maxTokens', () async {
      final mgr = _RecordingManager();
      final db = AppDatabase(NativeDatabase.memory());
      final scan = const ModelScanDone([
        ScannedModel(
          id: 'my-custom',
          fileName: 'MyCustom.gguf',
          sizeBytes: 500 * 1024 * 1024,
          sha256: 'deadbeef',
          quant: 'Q4_K_M',
        ),
      ]);
      final container = ProviderContainer(overrides: [
        modelManagerProvider.overrideWithValue(mgr),
        aiAssistantMessagesDaoProvider
            .overrideWithValue(db.aiAssistantMessagesDao),
        sharedPreferencesProvider.overrideWithValue(prefs),
        tokenManagerProvider.overrideWithValue(_FakeTokenManager()),
        modelScanNotifierProvider.overrideWith(() => _FakeScanNotifier(scan)),
        modelProviderProvider.overrideWith(() => _FakeCustomModelProvider()),
      ]);

      // 保持 autoDispose notifier 活跃，等待 build 后的 _init 微任务完成。
      final sub =
          container.listen(aiAssistantNotifierProvider.notifier, (_, _) {});
      final partialSub =
          container.listen(aiAssistantPartialTextProvider, (_, _) {});

      // 等待离开 AiRestoring（_init 完成，含 _ensureChatLoaded 的 load）。
      for (var i = 0; i < 200; i++) {
        if (container.read(aiAssistantNotifierProvider) is! AiRestoring) break;
        await Future.delayed(Duration.zero);
      }

      // C1：自定义默认模型应被解析并加载（旧 _findModelById 会返回 null 致死路）。
      expect(mgr.loadedId, 'my-custom');
      // X2：加载窗口应与当前角色 maxTokens（1024）一致，而非写死的 2048。
      expect(mgr.loadedContextSize, 1024);

      partialSub.close();
      sub.close();
      container.dispose();
    });
  });
}
