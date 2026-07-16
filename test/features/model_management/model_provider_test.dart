import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:llamadart/llamadart.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:nebula_flutter/core/services/llm/llm_engine_channel.dart';
import 'package:nebula_flutter/core/services/llm/model_manager.dart';
import 'package:nebula_flutter/core/services/llm/llm_providers.dart';
import 'package:nebula_flutter/core/services/platform_capability/platform_capability_detector.dart';
import 'package:nebula_flutter/core/services/platform_capability/platform_capability_interface.dart';
import 'package:nebula_flutter/core/utils/providers.dart';
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart';
import 'package:nebula_flutter/features/model_management/data/models/model_info.dart';
import 'package:nebula_flutter/features/model_management/data/repositories/model_download_repository.dart';
import 'package:nebula_flutter/features/model_management/data/repositories/model_storage_repository.dart';
import 'package:nebula_flutter/features/model_management/providers/model_download_notifier.dart';
import 'package:nebula_flutter/features/model_management/providers/model_provider.dart';

// ── Fakes ──────────────────────────────────────────────────────────────────

/// 记录 forceUnload 调用的假模型管理器。
class _FakeModelManager extends ModelManager {
  _FakeModelManager()
      : super(
          _FakeChannel(),
          _FakeChannel(),
          _FakeDetector(),
          ModelStorageRepository(),
        );

  bool forceUnloadCalled = false;

  @override
  Future<void> forceUnload() async {
    forceUnloadCalled = true;
  }
}

/// 不触碰原生引擎的假推理通道。
class _FakeChannel extends LlmEngineChannel {
  @override
  Future<void> load(String modelPath, {int contextSize = 2048}) async {}

  @override
  bool get isReady => false;

  @override
  Future<void> dispose() async {}

  @override
  Stream<String> streamChat(
    List<LlamaChatMessage> history, {
    int maxTokens = 256,
    double temp = 0.4,
    double penalty = 1.1,
    bool enableThinking = false,
    String? grammar,
  }) =>
      const Stream<String>.empty();
}

/// 可注入 [CapabilityFacts] 的假检测器。
class _FakeDetector extends PlatformCapabilityDetector {
  _FakeDetector([CapabilityFacts? facts])
      : _facts = facts ??
            const CapabilityFacts(
              availableMemoryBytes: 8 * 1024 * 1024 * 1024,
              totalMemoryBytes: 16 * 1024 * 1024 * 1024,
              gpuBackend: GpuBackend.auto,
              isGpuAvailable: true,
              platform: 'macos',
            );

  final CapabilityFacts _facts;

  @override
  Future<CapabilityFacts> detectFacts() async => _facts;

  @override
  Future<int> getFreeDiskBytes(String path) async => _freeBytes;

  int _freeBytes = 1024 * 1024 * 1024; // 默认 1GB
}

/// 可注射已下载 id 的假存储仓库。
class _FakeStorage extends ModelStorageRepository {
  bool verifyCalled = false;

  @override
  Future<bool> isDuplicate(ModelInfo model) async => false;

  @override
  Future<List<String>> listDownloadedModelIds() async => _ids;

  List<String> _ids = const <String>[];

  void seedDownloaded(List<String> ids) => _ids = ids;

  @override
  Future<String> verifyAndFinalize(ModelInfo model, String partPath) async {
    verifyCalled = true;
    return 'fake/${model.id}.gguf';
  }
}

/// 假下载仓库：成功流出完成进度，记录是否被调用。
class _FakeRepo extends ModelDownloadRepository {
  bool startCalled = false;

  @override
  Stream<DownloadProgress> start(
    ModelInfo model, {
    ReadOnlyCancelToken? cancelToken,
  }) async* {
    startCalled = true;
    yield Downloading(
      percent: 1.0,
      receivedBytes: model.sizeBytes,
      totalBytes: model.sizeBytes,
      speedBps: 0,
      etaSec: 0,
    );
  }
}

/// 假下载仓库：模拟 M-3 竞态——部分下载后以 [Paused] 事件终结流
/// （而非 Canceled/Error），用于验证 [ModelDownloadNotifier.start] 不会误入
/// 校验落盘分支。
class _FakePausedRepo extends ModelDownloadRepository {
  @override
  Stream<DownloadProgress> start(
    ModelInfo model, {
    ReadOnlyCancelToken? cancelToken,
  }) async* {
    yield Downloading(
      percent: 0.5,
      receivedBytes: (model.sizeBytes / 2).round(),
      totalBytes: model.sizeBytes,
      speedBps: 0,
      etaSec: 0,
    );
    yield Paused((model.sizeBytes / 2).round(), model.sizeBytes);
  }
}

/// 假认证 Notifier：初始已登录，状态可外部改写以触发登出监听。
class _FakeAuthNotifier extends AuthNotifier {
  @override
  AuthState build() => const AuthAuthenticated();
}

// ── 工具 ───────────────────────────────────────────────────────────────────

Future<SharedPreferences> _mockPrefs(Map<String, Object> values) async {
  SharedPreferences.setMockInitialValues(values);
  return SharedPreferences.getInstance();
}

ProviderContainer _providerContainer({
  required SharedPreferences prefs,
  required _FakeModelManager manager,
  required _FakeDetector detector,
  required _FakeStorage storage,
  required ModelDownloadRepository repo,
}) =>
    ProviderContainer(overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      modelManagerProvider.overrideWithValue(manager),
      platformCapabilityDetectorProvider.overrideWithValue(detector),
      modelStorageRepositoryProvider.overrideWithValue(storage),
      modelDownloadRepositoryProvider.overrideWithValue(repo),
      authNotifierProvider.overrideWith(() => _FakeAuthNotifier()),
    ]);

/// 直接注入给定 [ModelProviderState]，绕过真实 Notifier 的 manager/storage 初始化，
/// 仅用于验证派生 [aiChatAvailableProvider] 的判定逻辑。
class _FakeReadyProvider extends ModelProvider {
  final ModelProviderState _state;
  _FakeReadyProvider(this._state);
  @override
  ModelProviderState build() => _state;
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  // 单测运行环境下 path_provider 无原生实现，注册 mock 返回临时目录。
  binding.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel('plugins.flutter.io/path_provider'),
    (call) async {
      final dir = await Directory.systemTemp.createTemp('mm_models_');
      return dir.path;
    },
  );

  group('ModelProvider', () {
    test('enableAi 应 写 ai_enabled_pref=true 且 state.aiEnabled=true', () async {
      final prefs = await _mockPrefs(<String, Object>{});
      final manager = _FakeModelManager();
      final c = _providerContainer(
        prefs: prefs,
        manager: manager,
        detector: _FakeDetector(),
        storage: _FakeStorage(),
        repo: _FakeRepo(),
      );

      await c.read(modelProviderProvider.notifier).enableAi();

      expect(prefs.getBool('ai_enabled_pref'), isTrue);
      final state = c.read(modelProviderProvider);
      expect(state, isA<ModelProviderReady>());
      expect((state as ModelProviderReady).aiEnabled, isTrue);
    });

    test('disableAi 应 写 false 且调用 manager.forceUnload', () async {
      final prefs = await _mockPrefs(<String, Object>{});
      final manager = _FakeModelManager();
      final c = _providerContainer(
        prefs: prefs,
        manager: manager,
        detector: _FakeDetector(),
        storage: _FakeStorage(),
        repo: _FakeRepo(),
      );

      await c.read(modelProviderProvider.notifier).disableAi();

      expect(prefs.getBool('ai_enabled_pref'), isFalse);
      expect(manager.forceUnloadCalled, isTrue);
      expect((c.read(modelProviderProvider) as ModelProviderReady).aiEnabled,
          isFalse);
    });

    test('auth 登出 应 触发 forceUnload 且 state 转 initial', () async {
      final prefs = await _mockPrefs(<String, Object>{});
      final manager = _FakeModelManager();
      final c = _providerContainer(
        prefs: prefs,
        manager: manager,
        detector: _FakeDetector(),
        storage: _FakeStorage(),
        repo: _FakeRepo(),
      );

      // 触发 ModelProvider 构造与 auth 监听注册。
      c.read(modelProviderProvider);

      c.read(authNotifierProvider.notifier).state = const AuthUnauthenticated();
      // 等待 ref.listen 回调落定。
      await Future<void>.delayed(Duration.zero);

      expect(manager.forceUnloadCalled, isTrue);
      expect(c.read(modelProviderProvider), isA<ModelProviderInitial>());
    });

    test('getDefaultModelId 无显式默认 应 返回 qwen3', () async {
      final prefs = await _mockPrefs(<String, Object>{});
      final facts = const CapabilityFacts(
        availableMemoryBytes: 10 * 1024 * 1024 * 1024,
        totalMemoryBytes: 16 * 1024 * 1024 * 1024,
        gpuBackend: GpuBackend.auto,
        isGpuAvailable: true,
        platform: 'macos',
      );
      final c = _providerContainer(
        prefs: prefs,
        manager: _FakeModelManager(),
        detector: _FakeDetector(facts),
        storage: _FakeStorage(),
        repo: _FakeRepo(),
      );

      final id =
          await c.read(modelProviderProvider.notifier).getDefaultModelId();
      expect(id, 'qwen3');
    });

    test('getDefaultModelId RAM<6GB 应 返回 qwen3', () async {
      final prefs = await _mockPrefs(<String, Object>{});
      final facts = const CapabilityFacts(
        availableMemoryBytes: 2 * 1024 * 1024 * 1024,
        totalMemoryBytes: 4 * 1024 * 1024 * 1024,
        gpuBackend: GpuBackend.auto,
        isGpuAvailable: true,
        platform: 'macos',
      );
      final c = _providerContainer(
        prefs: prefs,
        manager: _FakeModelManager(),
        detector: _FakeDetector(facts),
        storage: _FakeStorage(),
        repo: _FakeRepo(),
      );

      final id =
          await c.read(modelProviderProvider.notifier).getDefaultModelId();
      expect(id, 'qwen3');
    });

    test('setDefaultModel 应 写 ai_model_config JSON 含 defaultModelId',
        () async {
      final prefs = await _mockPrefs(<String, Object>{});
      final c = _providerContainer(
        prefs: prefs,
        manager: _FakeModelManager(),
        detector: _FakeDetector(),
        storage: _FakeStorage(),
        repo: _FakeRepo(),
      );

      await c.read(modelProviderProvider.notifier).setDefaultModel('qwen3');

      final raw = prefs.getString('ai_model_config');
      expect(raw, isNotNull);
      expect(raw, contains('qwen3'));
      expect((c.read(modelProviderProvider) as ModelProviderReady).defaultModelId,
          'qwen3');
    });
  });

  group('ModelDownloadNotifier', () {
    test('start 空间不足 应 置 error 态且不发起下载', () async {
      final prefs = await _mockPrefs(<String, Object>{});
      final detector = _FakeDetector()
        .._freeBytes = 1024; // 远小于 所需 × 1.2
      final repo = _FakeRepo();
      final c = _providerContainer(
        prefs: prefs,
        manager: _FakeModelManager(),
        detector: detector,
        storage: _FakeStorage(),
        repo: repo,
      );

      final notifier =
          c.read(modelDownloadNotifierProvider('minicpm5').notifier);
      await notifier.start();

      expect(repo.startCalled, isFalse);
      expect(c.read(modelDownloadNotifierProvider('minicpm5')),
          isA<DownloadStatusError>());
    });

    test('start 完成后校验通过 应 置 downloaded 且触发校验落盘', () async {
      final prefs = await _mockPrefs(<String, Object>{});
      final detector = _FakeDetector()
        .._freeBytes = 100 * 1024 * 1024 * 1024; // 充足
      final storage = _FakeStorage()..seedDownloaded(const <String>[]);
      final repo = _FakeRepo();
      final c = _providerContainer(
        prefs: prefs,
        manager: _FakeModelManager(),
        detector: detector,
        storage: storage,
        repo: repo,
      );

      final notifier =
          c.read(modelDownloadNotifierProvider('minicpm5').notifier);
      await notifier.start();

      expect(storage.verifyCalled, isTrue);
      expect(c.read(modelDownloadNotifierProvider('minicpm5')),
          isA<DownloadStatusDownloaded>());
    });

    test('start 后仓库以 Paused 终态 不应 校验落盘（M-3 竞态拦截）', () async {
      final prefs = await _mockPrefs(<String, Object>{});
      final detector = _FakeDetector()
        .._freeBytes = 100 * 1024 * 1024 * 1024; // 充足
      final storage = _FakeStorage()..seedDownloaded(const <String>[]);
      // 模拟 pause 取消 token 后 repository 以 Paused 事件终结流。
      final repo = _FakePausedRepo();
      final c = _providerContainer(
        prefs: prefs,
        manager: _FakeModelManager(),
        detector: detector,
        storage: storage,
        repo: repo,
      );

      final notifier =
          c.read(modelDownloadNotifierProvider('minicpm5').notifier);
      await notifier.start();

      // 不应落入校验落盘分支（verifyAndFinalize 未被调用）。
      expect(storage.verifyCalled, isFalse);
      expect(c.read(modelDownloadNotifierProvider('minicpm5')),
          isA<DownloadStatusPaused>());
    });
  });

  group('aiChatAvailableProvider', () {
    ProviderContainer withState(ModelProviderState state) => ProviderContainer(
          overrides: [
            modelProviderProvider.overrideWith(() => _FakeReadyProvider(state)),
          ],
        );

    test('初始态 应 为 false', () async {
      final prefs = await _mockPrefs(<String, Object>{});
      final c = _providerContainer(
        prefs: prefs,
        manager: _FakeModelManager(),
        detector: _FakeDetector(),
        storage: _FakeStorage(),
        repo: _FakeRepo(),
      );
      expect(c.read(aiChatAvailableProvider), isFalse);
    });

    test('aiEnabled=false 或 仅下载 embedding 模型 应 为 false', () {
      // AI 未启用（即便已下载 chat 模型）。
      final c1 = withState(const ModelProviderReady(
        aiEnabled: false,
        defaultModelId: null,
        downloadedIds: ['qwen3'],
      ));
      expect(c1.read(aiChatAvailableProvider), isFalse);

      // AI 已启用，但只下载了 embedding 语义模型、无 chat 模型。
      final c2 = withState(const ModelProviderReady(
        aiEnabled: true,
        defaultModelId: null,
        downloadedIds: ['minilm_embed'],
      ));
      expect(c2.read(aiChatAvailableProvider), isFalse);
    });

    test('aiEnabled=true 且 已下载 chat 模型 应 为 true', () {
      final c = withState(const ModelProviderReady(
        aiEnabled: true,
        defaultModelId: null,
        downloadedIds: ['qwen3'],
      ));
      expect(c.read(aiChatAvailableProvider), isTrue);
    });

    test('aiEnabled=true 且 已下载用户自带 GGUF（非预置 id）应 为 true', () {
      final c = withState(const ModelProviderReady(
        aiEnabled: true,
        defaultModelId: null,
        downloadedIds: ['my-custom-7b-q4'],
      ));
      expect(c.read(aiChatAvailableProvider), isTrue,
          reason: '手动导入模型也应点亮 AI 入口');
    });
  });
}
