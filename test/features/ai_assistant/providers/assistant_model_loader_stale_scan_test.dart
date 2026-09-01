/// AssistantModelLoader 过期扫描回归测试（2026-09-01「首次下载后误报未下载」）。
///
/// 场景复刻：刚装 App 时模型设置页先把空目录扫成 `ModelScanDone([])` 缓存；
/// 用户下载 + 设为默认后进入 AI 助手页，`tryAutoLoadChatModel` 读到**过期
/// Done**（不含默认模型）→ 旧实现直接判 `notDownloaded`。
///
/// 行为契约：Done 中未匹配到默认模型 → 重扫一次再匹配（真没下载时重扫仍空，
/// 照常 `notDownloaded`，不误判成功）。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/llm/llm_engine_channel.dart';
import 'package:nebula_flutter/core/services/llm/llm_providers.dart';
import 'package:nebula_flutter/core/services/llm/model_info.dart';
import 'package:nebula_flutter/core/services/llm/model_manager.dart';
import 'package:nebula_flutter/core/services/llm/model_storage_repository.dart';
import 'package:nebula_flutter/core/services/llm/runtime/local_llm_resource_manager.dart';
import 'package:nebula_flutter/core/services/platform_capability/platform_capability_detector.dart';
import 'package:nebula_flutter/features/ai_assistant/providers/assistant_model_loader.dart';
import 'package:nebula_flutter/features/model_management/data/repositories/model_scanner.dart';
import 'package:nebula_flutter/features/model_management/providers/model_provider.dart';

const _m1 = ScannedModel(
  id: 'm1',
  fileName: 'm1.gguf',
  sizeBytes: 1024,
  quant: 'Q4_K_M',
);

/// 模拟「扫描状态过期」：build 返回下载前的空 Done，scan() 才产生新结果。
class _StaleScanNotifier extends ModelScanNotifier {
  int scanCalls = 0;

  @override
  ModelScanState build() => const ModelScanDone(<ScannedModel>[]);

  @override
  Future<void> scan() async {
    scanCalls++;
    state = const ModelScanDone([_m1]);
  }
}

/// 假 ModelProvider：默认模型 m1（已配置）。
class _FakeModelProvider extends ModelProvider {
  @override
  ModelProviderState build() => const ModelProviderReady(
        aiEnabled: true,
        defaultModelId: 'm1',
        downloadedIds: ['m1'],
      );
}

class _FakeChannel extends LlmEngineChannel {
  _FakeChannel() : super();
}

class _FakeDetector extends PlatformCapabilityDetector {
  _FakeDetector() : super();
}

/// 假 ModelManager：isReady 由 ensureChatLoaded 联动置位。
class _FakeManager extends ModelManager {
  _FakeManager() : super(_FakeChannel(), _FakeChannel(), _FakeDetector(),
      ModelStorageRepository());

  bool readyFlag = false;

  @override
  bool get isReady => readyFlag;
}

/// 假资源管理器：记录装载请求并联动 manager 就绪。
class _RecordingResourceManager implements LocalLlmResourceManager {
  _RecordingResourceManager(this._manager);
  final _FakeManager _manager;
  ModelInfo? lastEnsureChatModel;

  @override
  bool get isChatLoaded => _manager.readyFlag;

  @override
  Future<void> ensureChatLoaded(ModelInfo model) async {
    lastEnsureChatModel = model;
    _manager.readyFlag = true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// 假资源管理器：装载时抛完整性校验失败（模拟 ModelManager.load 内
/// ModelIntegrityVerifier 基线比对不通过 → ModelLoadException(integrityFailure)）。
class _IntegrityFailResourceManager implements LocalLlmResourceManager {
  @override
  bool get isChatLoaded => false;

  @override
  Future<void> ensureChatLoaded(ModelInfo model) async {
    throw const ModelLoadException(
      '模型文件完整性校验失败（SHA256 与基线不一致，文件可能已被篡改）',
      integrityFailure: true,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  test('scan Done 过期（不含默认模型）应 重扫一次后装载成功', () async {
    final container = ProviderContainer(
      overrides: [
        modelManagerProvider.overrideWithValue(_FakeManager()),
        localLlmResourceManagerProvider.overrideWith(
          (ref) => _RecordingResourceManager(
            ref.read(modelManagerProvider) as _FakeManager,
          ),
        ),
        modelScanNotifierProvider.overrideWith(_StaleScanNotifier.new),
        modelProviderProvider.overrideWith(_FakeModelProvider.new),
      ],
    );
    addTearDown(container.dispose);

    final scanNotifier =
        container.read(modelScanNotifierProvider.notifier) as _StaleScanNotifier;
    ModelInfo? loaded;
    // 经局部 Provider 取 Ref（AssistantModelLoader 收 Ref 而非 ProviderContainer）。
    final loader = container.read(
      Provider<AssistantModelLoader>(
        (ref) => AssistantModelLoader(
          ref: ref,
          onChatModelLoaded: (m) => loaded = m,
        ),
      ),
    );

    final result = await loader.tryAutoLoadChatModel();

    expect(result, LlmReadyResult.success, reason: '过期 Done 应触发重扫而非误判未下载');
    expect(scanNotifier.scanCalls, 1, reason: '默认模型未匹配时必须重扫一次');
    expect(loaded?.id, 'm1');
    expect(
      (container.read(localLlmResourceManagerProvider)
              as _RecordingResourceManager)
          .lastEnsureChatModel
          ?.id,
      'm1',
    );
  });

  test('完整性校验失败（integrityFailure）应 返回 verifyFailed', () async {
    final container = ProviderContainer(
      overrides: [
        modelManagerProvider.overrideWithValue(_FakeManager()),
        // ensureChatLoaded 抛完整性校验失败 → loader 必须映射 verifyFailed
        //（而非笼统 loadError），UI 据此给「删除后重新下载」引导。
        localLlmResourceManagerProvider
            .overrideWith((ref) => _IntegrityFailResourceManager()),
        modelScanNotifierProvider.overrideWith(_StaleScanNotifier.new),
        modelProviderProvider.overrideWith(_FakeModelProvider.new),
      ],
    );
    addTearDown(container.dispose);

    final loader = container.read(
      Provider<AssistantModelLoader>(
        (ref) => AssistantModelLoader(ref: ref, onChatModelLoaded: (_) {}),
      ),
    );

    final result = await loader.tryAutoLoadChatModel();

    expect(result, LlmReadyResult.verifyFailed,
        reason: 'integrityFailure 应映射 verifyFailed（引导删除重下）而非 loadError');
  });

  test('重扫仍无默认模型 应 照常 notDownloaded（不误判成功）', () async {
    final container = ProviderContainer(
      overrides: [
        modelManagerProvider.overrideWithValue(_FakeManager()),
        localLlmResourceManagerProvider.overrideWith(
          (ref) => _RecordingResourceManager(
            ref.read(modelManagerProvider) as _FakeManager,
          ),
        ),
        // scan 恒空（真没下载）。
        modelScanNotifierProvider.overrideWith(_AlwaysEmptyScanNotifier.new),
        modelProviderProvider.overrideWith(_FakeModelProvider.new),
      ],
    );
    addTearDown(container.dispose);

    final loader = container.read(
      Provider<AssistantModelLoader>(
        (ref) => AssistantModelLoader(ref: ref, onChatModelLoaded: (_) {}),
      ),
    );

    final result = await loader.tryAutoLoadChatModel();

    expect(result, LlmReadyResult.notDownloaded);
  });
}

/// 恒空的扫描 notifier（真没下载的场景）。
class _AlwaysEmptyScanNotifier extends ModelScanNotifier {
  @override
  ModelScanState build() => const ModelScanDone(<ScannedModel>[]);

  @override
  Future<void> scan() async {
    state = const ModelScanDone(<ScannedModel>[]);
  }
}
