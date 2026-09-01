import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:llamadart/llamadart.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:riverpod/misc.dart' show Override;

import 'package:nebula_flutter/core/services/llm/llm_engine_channel.dart';
import 'package:nebula_flutter/core/services/llm/model_integrity_verifier.dart';
import 'package:nebula_flutter/core/services/llm/model_manager.dart';
import 'package:nebula_flutter/core/services/llm/llm_providers.dart';
import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/core/services/platform_capability/platform_capability_detector.dart';
import 'package:nebula_flutter/core/services/platform_capability/platform_capability_interface.dart';
import 'package:nebula_flutter/core/utils/providers.dart';
import 'package:nebula_flutter/features/model_management/data/models/model_info.dart';
import 'package:nebula_flutter/features/model_management/data/repositories/model_scanner.dart';
import 'package:nebula_flutter/core/services/llm/model_storage_repository.dart';
import 'package:nebula_flutter/features/model_management/providers/model_download_notifier.dart';
import 'package:nebula_flutter/features/model_management/providers/model_provider.dart';
import 'package:nebula_flutter/features/model_management/ui/widgets/detected_model_card.dart';
import 'package:nebula_flutter/features/model_management/ui/widgets/manual_mode_guide.dart';
import 'package:nebula_flutter/features/model_management/ui/widgets/model_download_card.dart';

// ── Fakes ────────────────────────────────────────────────────────────────────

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

/// 可注入状态/就绪/已加载 id 的假管理器。
class _FakeManager extends ModelManager {
  _FakeManager(ModelLoadStatus status, this._ready, this._loadedId)
      : _statusNotifier = ValueNotifier(status),
        super(_FakeChannel(), _FakeChannel(), _FakeDetector(), _FakeStorage());

  final ValueNotifier<ModelLoadStatus> _statusNotifier;
  final bool _ready;
  final String? _loadedId;

  @override
  ValueNotifier<ModelLoadStatus> get status => _statusNotifier;

  @override
  bool get isReady => _ready;

  @override
  String? get loadedModelId => _loadedId;
}

/// 固定返回 [CapabilityFacts] 的假检测器。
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
  Future<int> getFreeDiskBytes(String path) async => 100 * 1024 * 1024 * 1024;
}

/// 假存储仓库（不触碰真实目录）。
class _FakeStorage extends ModelStorageRepository {
  @override
  Future<bool> isDuplicate(ModelInfo model) async => false;

  @override
  Future<List<String>> listDownloadedModelIds() async => const <String>[];

  @override
  Future<String> finalPathForId(String id) async => '/fake/models/$id.gguf';
}

/// 假完整性校验器：verify 恒成功（v14 设置默认弹窗流程用）。
class _FakeVerifier extends ModelIntegrityVerifier {
  _FakeVerifier()
      : super(dao: _memoryDb().modelIntegrityBaselinesDao);

  static AppDatabase _memoryDb() =>
      AppDatabase.forTesting(NativeDatabase.memory());

  @override
  Future<void> verify({required String id, required File file}) async {}
}

/// 固定状态的假 ModelProvider。
class _FakeModelProvider extends ModelProvider {
  _FakeModelProvider(this._state);
  final ModelProviderState _state;

  @override
  ModelProviderState build() => _state;
}

/// 固定状态的假扫描 Notifier。
class _FakeScanNotifier extends ModelScanNotifier {
  _FakeScanNotifier(this._state);
  final ModelScanState _state;

  @override
  ModelScanState build() => _state;
}

/// 固定状态的假下载 Notifier（family 参数 = modelId）。
class _FakeDownloadNotifier extends ModelDownloadNotifier {
  _FakeDownloadNotifier(this._status, super.modelId);
  final DownloadStatus _status;

  @override
  DownloadStatus build() => _status;
}

// ── 工具 ─────────────────────────────────────────────────────────────────────

/// 渲染单卡片的辅助方法。
Future<void> pumpCard(WidgetTester tester, Widget card,
    {List<Override> extra = const []}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: extra,
      child: MaterialApp(
        theme: ThemeData.light(useMaterial3: true),
        home: Scaffold(body: card),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  // 单测运行环境下 path_provider 无原生实现，注册 mock 返回临时目录。
  binding.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel('plugins.flutter.io/path_provider'),
    (call) async {
      final dir = await Directory.systemTemp.createTemp('mm_w_');
      return dir.path;
    },
  );

  group('ModelDownloadCard', () {
    testWidgets('idle 状态 应 渲染 模型元信息、来源徽章与下载按钮', (tester) async {
      await pumpCard(
        tester,
        const ModelDownloadCard(modelId: 'minicpm5'),
        extra: [
          modelDownloadNotifierProvider.overrideWith2(
            (id) => _FakeDownloadNotifier(const DownloadStatusIdle(), id),
          ),
        ],
      );

      expect(find.text('Qwen2.5-0.5B-Instruct'), findsOneWidget);
      expect(find.text('来源：ModelScope（魔搭社区）'), findsOneWidget);
      // idle 态应渲染动作行，提供「下载模型」入口。
      expect(find.widgetWithText(FilledButton, '下载模型'), findsOneWidget);
    });

    testWidgets('downloading 状态 应 渲染 进度与暂停/取消', (tester) async {
      await pumpCard(
        tester,
        const ModelDownloadCard(modelId: 'minicpm5'),
        extra: [
          modelDownloadNotifierProvider.overrideWith2(
            (id) => _FakeDownloadNotifier(
              const DownloadStatusDownloading(
                percent: 0.5,
                received: 5 * 1024 * 1024,
                total: 10 * 1024 * 1024,
                speedBps: 0,
                etaSec: 0,
              ),
              id,
            ),
          ),
        ],
      );

      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(find.widgetWithText(TextButton, '暂停下载'), findsOneWidget);
      expect(find.widgetWithText(TextButton, '取消下载'), findsOneWidget);
    });

    testWidgets('error 状态 应 渲染 失败文案与重试按钮', (tester) async {
      await pumpCard(
        tester,
        const ModelDownloadCard(modelId: 'minicpm5'),
        extra: [
          modelDownloadNotifierProvider.overrideWith2(
            (id) => _FakeDownloadNotifier(
              const DownloadStatusError('网络中断'),
              id,
            ),
          ),
        ],
      );

      expect(find.textContaining('下载失败：网络中断'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, '重试下载'), findsOneWidget);
    });

    testWidgets('skipped 状态 应 渲染 去重跳过提示', (tester) async {
      await pumpCard(
        tester,
        const ModelDownloadCard(modelId: 'minicpm5'),
        extra: [
          modelDownloadNotifierProvider.overrideWith2(
            (id) => _FakeDownloadNotifier(const DownloadStatusSkipped(), id),
          ),
        ],
      );

      expect(find.textContaining('已存在相同模型'), findsOneWidget);
    });

    testWidgets('downloaded 非默认状态 应 渲染 已下载完成提示与设为默认按钮',
        (tester) async {
      await pumpCard(
        tester,
        const ModelDownloadCard(modelId: 'minicpm5'),
        extra: [
          modelDownloadNotifierProvider.overrideWith2(
            (id) => _FakeDownloadNotifier(const DownloadStatusDownloaded(), id),
          ),
          modelProviderProvider.overrideWith(
            () => _FakeModelProvider(
              const ModelProviderReady(
                aiEnabled: false,
                defaultModelId: 'qwen3',
                downloadedIds: ['minicpm5', 'qwen3'],
              ),
            ),
          ),
          modelManagerProvider.overrideWithValue(
            _FakeManager(const ModelLoadStatusReady(), true, 'qwen3'),
          ),
        ],
      );

      expect(find.textContaining('已下载完成'), findsOneWidget);
      // 完成态动作行提供「设为默认」切换入口（修复此前无切换入口）。
      expect(find.widgetWithText(TextButton, '设为默认'), findsOneWidget);
    });

    testWidgets('downloaded 默认状态 应 渲染 默认模型禁用徽章', (tester) async {
      await pumpCard(
        tester,
        const ModelDownloadCard(modelId: 'minicpm5'),
        extra: [
          modelDownloadNotifierProvider.overrideWith2(
            (id) => _FakeDownloadNotifier(const DownloadStatusDownloaded(), id),
          ),
          modelProviderProvider.overrideWith(
            () => _FakeModelProvider(
              const ModelProviderReady(
                aiEnabled: true,
                defaultModelId: 'minicpm5',
                downloadedIds: ['minicpm5', 'qwen3'],
              ),
            ),
          ),
          modelManagerProvider.overrideWithValue(
            _FakeManager(const ModelLoadStatusReady(), true, 'minicpm5'),
          ),
        ],
      );

      expect(find.widgetWithText(FilledButton, '默认模型'), findsOneWidget);
    });

    testWidgets('downloaded 非默认 点击 设为默认 应 更新默认模型', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      await pumpCard(
        tester,
        const ModelDownloadCard(modelId: 'minicpm5'),
        extra: [
          modelDownloadNotifierProvider.overrideWith2(
            (id) => _FakeDownloadNotifier(const DownloadStatusDownloaded(), id),
          ),
          // 用真实 ModelProvider 跑完整 setDefaultModel 流程（unloadChat + state 更新），
          // 其依赖以假实现注入，避免触达原生引擎。
          sharedPreferencesProvider.overrideWithValue(prefs),
          modelManagerProvider.overrideWithValue(
            _FakeManager(const ModelLoadStatusReady(), true, 'qwen3'),
          ),
          modelStorageRepositoryProvider.overrideWithValue(_FakeStorage()),
          // v14：「设为默认」经完整性校验弹窗，注入恒成功假校验器。
          modelIntegrityVerifierProvider.overrideWithValue(_FakeVerifier()),
        ],
      );

      // 初始无默认设定（prefs 为空）→ 渲染「设为默认」。
      expect(find.widgetWithText(TextButton, '设为默认'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, '设为默认'));
      // 弹窗打开（verifying 态含无限 spinner，固定帧 pump 而非 pumpAndSettle）。
      await tester.pump();
      await tester.pump(); // postFrame 回调执行校验 + setDefaultModel + pop
      await tester.pumpAndSettle(); // 弹窗关闭动画（此时无持续动画）

      final container = ProviderScope.containerOf(
        tester.element(find.byType(ModelDownloadCard)),
      );
      final state = container.read(modelProviderProvider);
      expect(state, isA<ModelProviderReady>());
      expect((state as ModelProviderReady).defaultModelId, 'minicpm5');
    });
  });

  group('DetectedModelCard', () {
    final model = const ScannedModel(
      id: 'minicpm5',
      fileName: 'MiniCPM5-1B-Q4_K_M.gguf',
      sizeBytes: 688 * 1024 * 1024,
      quant: 'Q4_K_M',
    );

    testWidgets('非默认模型 应 渲染 设为默认按钮', (tester) async {
      await pumpCard(
        tester,
        DetectedModelCard(model: model),
        extra: [
          modelManagerProvider.overrideWithValue(
            _FakeManager(const ModelLoadStatusLoading(), false, null),
          ),
          modelProviderProvider.overrideWith(
            () => _FakeModelProvider(
              const ModelProviderReady(
                aiEnabled: false,
                defaultModelId: 'qwen3',
                downloadedIds: ['minicpm5'],
              ),
            ),
          ),
        ],
      );

      expect(find.text('MiniCPM5-1B-Q4_K_M.gguf'), findsOneWidget);
      expect(find.widgetWithText(TextButton, '设为默认'), findsOneWidget);
    });

    testWidgets('默认模型 应 渲染 默认模型徽章', (tester) async {
      await pumpCard(
        tester,
        DetectedModelCard(model: model),
        extra: [
          modelManagerProvider.overrideWithValue(
            _FakeManager(const ModelLoadStatusReady(), true, 'minicpm5'),
          ),
          modelProviderProvider.overrideWith(
            () => _FakeModelProvider(
              const ModelProviderReady(
                aiEnabled: true,
                defaultModelId: 'minicpm5',
                downloadedIds: ['minicpm5'],
              ),
            ),
          ),
        ],
      );

      expect(find.widgetWithText(FilledButton, '默认模型'), findsOneWidget);
      expect(find.text('已加载'), findsOneWidget);
    });
  });

  group('ManualModeGuide', () {
    testWidgets('初始态 应 渲染 引导文案与刷新扫描按钮', (tester) async {
      await pumpCard(
        tester,
        const ManualModeGuide(),
        extra: [
          modelScanNotifierProvider
              .overrideWith(() => _FakeScanNotifier(const ModelScanIdle())),
        ],
      );

      expect(find.textContaining('GGUF 模型文件放入以下目录'), findsOneWidget);
      expect(find.textContaining('iOS 沙盒限制'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, '刷新扫描'), findsOneWidget);
    });

    testWidgets('scanning 态 应 渲染 扫描中提示且按钮禁用', (tester) async {
      await pumpCard(
        tester,
        const ManualModeGuide(),
        extra: [
          modelScanNotifierProvider.overrideWith(
            () => _FakeScanNotifier(const ModelScanScanning()),
          ),
        ],
      );

      expect(find.text('正在扫描模型目录…'), findsOneWidget);
      final btn = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, '刷新扫描'),
      );
      expect(btn.onPressed, isNull);
    });

    testWidgets('done 空列表 应 渲染 未扫描到提示', (tester) async {
      await pumpCard(
        tester,
        const ManualModeGuide(),
        extra: [
          modelScanNotifierProvider.overrideWith(
            () => _FakeScanNotifier(const ModelScanDone(<ScannedModel>[])),
          ),
        ],
      );

      expect(find.text('未扫描到新的 GGUF 模型文件。'), findsOneWidget);
    });
  });
}
