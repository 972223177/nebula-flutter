import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:llamadart/llamadart.dart';
import 'package:riverpod/misc.dart' show Override;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:nebula_flutter/core/constants/route_paths.dart';

import 'package:nebula_flutter/core/services/llm/llm_engine_channel.dart';
import 'package:nebula_flutter/core/services/llm/model_manager.dart';
import 'package:nebula_flutter/core/services/platform_capability/platform_capability_detector.dart';
import 'package:nebula_flutter/core/services/platform_capability/platform_capability_interface.dart';
import 'package:nebula_flutter/core/utils/providers.dart';
import 'package:nebula_flutter/features/ai/providers/model_setup_notifier.dart';
import 'package:nebula_flutter/features/model_management/data/models/model_info.dart';
import 'package:nebula_flutter/features/model_management/data/repositories/model_storage_repository.dart';
import 'package:nebula_flutter/features/model_management/providers/model_download_notifier.dart';
import 'package:nebula_flutter/features/model_management/providers/model_management_providers.dart';
import 'package:nebula_flutter/features/model_management/ui/dialogs/download_confirm_dialogs.dart';
import 'package:nebula_flutter/features/model_management/ui/dialogs/first_auth_dialog.dart';
import 'package:nebula_flutter/features/model_management/ui/model_setup_page.dart';
import 'package:nebula_flutter/features/model_management/ui/widgets/model_download_card.dart';

// ── Fakes ────────────────────────────────────────────────────────────────────

/// 固定返回 [ModelSetupState] 的假 Notifier。
class _FakeSetupNotifier extends ModelSetupNotifier {
  _FakeSetupNotifier(this._state);
  final ModelSetupState _state;

  @override
  ModelSetupState build() => _state;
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
}

/// 固定状态 + 固定默认 id 的假 ModelProvider（避免 initState 异步拉取）。
class _FakeModelProvider extends ModelProvider {
  _FakeModelProvider(this._state, this._defaultId);
  final ModelProviderState _state;
  final String _defaultId;

  @override
  ModelProviderState build() => _state;

  @override
  Future<String> getDefaultModelId() async => _defaultId;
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

/// 渲染整页 [ModelSetupPage]。
Future<void> pumpPage(WidgetTester tester, {List<Override> extra = const []}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: extra,
      child: const MaterialApp(home: ModelSetupPage()),
    ),
  );
  await tester.pumpAndSettle();
}

/// 渲染单个 Dialog。
Future<void> pumpDialog(WidgetTester tester, Widget dialog,
    {List<Override> extra = const []}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: extra,
      child: MaterialApp(home: dialog),
    ),
  );
  await tester.pumpAndSettle();
}

/// 首页探针：仅用于验证根路由下返回键兜底跳转到 /conversations。
class _HomeProbe extends StatelessWidget {
  const _HomeProbe();

  @override
  Widget build(BuildContext context) =>
      const Scaffold(body: Center(child: Text('CONVERSATIONS_HOME')));
}

/// 以 [RoutePaths.modelSetup] 为根路由渲染整页（无上一页，canPop=false 兜底场景）。
Future<void> pumpAtRoot(WidgetTester tester,
    {required ModelSetupState setupState, List<Override> extra = const []}) async {
  final router = GoRouter(
    initialLocation: RoutePaths.modelSetup,
    routes: [
      GoRoute(
        path: RoutePaths.modelSetup,
        builder: (_, _) => const ModelSetupPage(),
      ),
      GoRoute(
        path: RoutePaths.conversations,
        builder: (_, _) => const _HomeProbe(),
      ),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: <Override>[
        modelSetupNotifierProvider.overrideWith(
          () => _FakeSetupNotifier(setupState),
        ),
        modelProviderProvider.overrideWith(
          () => _FakeModelProvider(
            const ModelProviderReady(
              aiEnabled: true,
              defaultModelId: 'minicpm5',
              downloadedIds: [],
            ),
            'minicpm5',
          ),
        ),
        ...extra,
      ],
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // 单测运行环境下 path_provider 无原生实现，注册 mock 返回临时目录。
  TestWidgetsFlutterBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
    const MethodChannel('plugins.flutter.io/path_provider'),
    (call) async {
      final dir = await Directory.systemTemp.createTemp('msp_w_');
      return dir.path;
    },
  );

  // 预置 ai_enabled_pref，避免 Supported 态自动弹出 FirstAuthDialog 干扰断言。
  SharedPreferences.setMockInitialValues(const {'ai_enabled_pref': true});

  group('ModelSetupPage 降级态（_DegradeBody）', () {
    testWidgets('Unsupported 状态 应 渲染 设备不支持说明与原因', (tester) async {
      await pumpPage(
        tester,
        extra: [
          modelSetupNotifierProvider.overrideWith(
            () => _FakeSetupNotifier(
              const ModelSetupUnsupported('缺少 NPU 加速单元'),
            ),
          ),
          modelProviderProvider.overrideWith(
            () => _FakeModelProvider(
              const ModelProviderReady(
                aiEnabled: true,
                defaultModelId: 'minicpm5',
                downloadedIds: [],
              ),
              'minicpm5',
            ),
          ),
        ],
      );

      expect(find.text('您的设备暂不支持 AI 功能'), findsOneWidget);
      expect(find.textContaining('缺少 NPU 加速单元'), findsOneWidget);
    });

    testWidgets('Unavailable 状态 应 渲染 引擎不可用说明与错误详情', (tester) async {
      await pumpPage(
        tester,
        extra: [
          modelSetupNotifierProvider.overrideWith(
            () => _FakeSetupNotifier(
              const ModelSetupUnavailable('llamadart 原生运行时加载失败：dlopen 失败'),
            ),
          ),
          modelProviderProvider.overrideWith(
            () => _FakeModelProvider(
              const ModelProviderReady(
                aiEnabled: true,
                defaultModelId: 'minicpm5',
                downloadedIds: [],
              ),
              'minicpm5',
            ),
          ),
        ],
      );

      expect(find.text('AI 功能暂时不可用'), findsOneWidget);
      expect(
        find.textContaining('llamadart 原生运行时加载失败'),
        findsOneWidget,
      );
      expect(find.widgetWithText(FilledButton, '重试检测'), findsOneWidget);
    });

    testWidgets('Checking 状态 应 渲染 加载指示器', (tester) async {
      // 注意：加载指示器是无限动画，不能用 pumpAndSettle（会超时），仅 pump 一次。
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            modelSetupNotifierProvider.overrideWith(
              () => _FakeSetupNotifier(const ModelSetupChecking()),
            ),
            modelProviderProvider.overrideWith(
              () => _FakeModelProvider(
                const ModelProviderReady(
                  aiEnabled: true,
                  defaultModelId: 'minicpm5',
                  downloadedIds: [],
                ),
                'minicpm5',
              ),
            ),
          ],
          child: const MaterialApp(home: ModelSetupPage()),
        ),
      );
      await tester.pump();

      expect(find.byType(CircularProgressIndicator), findsWidgets);
    });
  });

  group('ModelSetupPage Supported 三区', () {
    testWidgets('Supported 状态 应 渲染 AppBar 返回按钮（与降级态一致）',
        (tester) async {
      final prefs = await SharedPreferences.getInstance();

      await pumpPage(
        tester,
        extra: [
          modelSetupNotifierProvider
              .overrideWith(
                () => _FakeSetupNotifier(const ModelSetupSupported(GpuBackend.cpu)),
              ),
          modelDownloadNotifierProvider.overrideWith2(
            (id) => _FakeDownloadNotifier(const DownloadStatusIdle(), id),
          ),
          modelScanNotifierProvider
              .overrideWith(() => _FakeScanNotifier(const ModelScanIdle())),
          modelProviderProvider.overrideWith(
            () => _FakeModelProvider(
              const ModelProviderReady(
                aiEnabled: true,
                defaultModelId: 'minicpm5',
                downloadedIds: [],
              ),
              'minicpm5',
            ),
          ),
          sharedPreferencesProvider.overrideWithValue(prefs),
        ],
      );

      // 与降级态对齐：Supported 态也显式提供返回键，避免返回入口跨状态不一致。
      expect(find.byType(BackButton), findsOneWidget);
    });

    testWidgets('应 渲染 下载模型/手动导入/已检测到模型 三区与两张下载卡片',
        (tester) async {
      final prefs = await SharedPreferences.getInstance();

      await pumpPage(
        tester,
        extra: [
          modelSetupNotifierProvider
              .overrideWith(
                () => _FakeSetupNotifier(const ModelSetupSupported(GpuBackend.cpu)),
              ),
          modelDownloadNotifierProvider.overrideWith2(
            (id) => _FakeDownloadNotifier(const DownloadStatusIdle(), id),
          ),
          modelScanNotifierProvider
              .overrideWith(() => _FakeScanNotifier(const ModelScanIdle())),
          modelProviderProvider.overrideWith(
            () => _FakeModelProvider(
              const ModelProviderReady(
                aiEnabled: true,
                defaultModelId: 'minicpm5',
                downloadedIds: [],
              ),
              'minicpm5',
            ),
          ),
          sharedPreferencesProvider.overrideWithValue(prefs),
        ],
      );

      // 三区标题。
      expect(find.text('手动导入'), findsOneWidget);
      expect(find.text('已检测到的模型'), findsOneWidget);
      // 两张下载卡片各渲染一个「下载模型」按钮（idle 态动作行现已可达）。
      expect(find.widgetWithText(FilledButton, '下载模型'), findsNWidgets(2));

      // 两张下载卡片（minicpm5 + qwen3）。
      expect(find.byType(ModelDownloadCard), findsNWidgets(2));
      expect(find.text('Qwen2.5-0.5B-Instruct'), findsOneWidget);
      expect(find.text('Qwen2.5-1.5B-Instruct'), findsOneWidget);

      // 检测区空态文案。
      expect(
        find.textContaining('尚未检测到模型'),
        findsOneWidget,
      );
    });

    testWidgets('聊天模型已下载 应 渲染 返回聊天引导横幅（断层 A 反向闭环）',
        (tester) async {
      final prefs = await SharedPreferences.getInstance();

      await pumpPage(
        tester,
        extra: [
          modelSetupNotifierProvider
              .overrideWith(
                () => _FakeSetupNotifier(const ModelSetupSupported(GpuBackend.cpu)),
              ),
          modelDownloadNotifierProvider.overrideWith2(
            (id) => _FakeDownloadNotifier(
              id == 'minicpm5'
                  ? const DownloadStatusDownloaded()
                  : const DownloadStatusIdle(),
              id,
            ),
          ),
          modelScanNotifierProvider
              .overrideWith(() => _FakeScanNotifier(const ModelScanIdle())),
          modelProviderProvider.overrideWith(
            () => _FakeModelProvider(
              const ModelProviderReady(
                aiEnabled: true,
                defaultModelId: 'minicpm5',
                downloadedIds: ['minicpm5'],
              ),
              'minicpm5',
            ),
          ),
          sharedPreferencesProvider.overrideWithValue(prefs),
        ],
      );

      expect(
        find.text('模型已就绪，返回聊天页即可使用 AI 建议'),
        findsOneWidget,
      );
    });

    testWidgets('已检测到模型 应 在 第三区 渲染 DetectedModelCard', (tester) async {
      final prefs = await SharedPreferences.getInstance();
      final scanned = ScannedModel(
        id: 'minicpm5',
        fileName: 'MiniCPM5-1B-Q4_K_M.gguf',
        sizeBytes: 688 * 1024 * 1024,
        sha256: 'a' * 64,
        quant: 'Q4_K_M',
      );

      await pumpPage(
        tester,
        extra: [
          modelSetupNotifierProvider
              .overrideWith(
                () => _FakeSetupNotifier(const ModelSetupSupported(GpuBackend.cpu)),
              ),
          modelDownloadNotifierProvider.overrideWith2(
            (id) => _FakeDownloadNotifier(const DownloadStatusIdle(), id),
          ),
          modelScanNotifierProvider.overrideWith(
            () => _FakeScanNotifier(ModelScanDone(<ScannedModel>[scanned])),
          ),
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
              'minicpm5',
            ),
          ),
          sharedPreferencesProvider.overrideWithValue(prefs),
        ],
      );

      expect(find.text('MiniCPM5-1B-Q4_K_M.gguf'), findsOneWidget);
    });
  });

    testWidgets('内置 Embedding 卡 应 渲染 已内置免下载状态与模型名',
        (tester) async {
      final prefs = await SharedPreferences.getInstance();

      await pumpPage(
        tester,
        extra: [
          modelSetupNotifierProvider
              .overrideWith(
                () => _FakeSetupNotifier(const ModelSetupSupported(GpuBackend.cpu)),
              ),
          modelDownloadNotifierProvider.overrideWith2(
            (id) => _FakeDownloadNotifier(const DownloadStatusIdle(), id),
          ),
          modelScanNotifierProvider
              .overrideWith(() => _FakeScanNotifier(const ModelScanIdle())),
          modelProviderProvider.overrideWith(
            () => _FakeModelProvider(
              const ModelProviderReady(
                aiEnabled: true,
                defaultModelId: 'minicpm5',
                downloadedIds: [],
              ),
              'minicpm5',
            ),
          ),
          sharedPreferencesProvider.overrideWithValue(prefs),
        ],
      );

      // 第三张卡：随包内置的 embedding 模型。
      expect(find.text('all-MiniLM-L6-v2'), findsOneWidget);
      expect(find.text('已内置 · 免下载'), findsOneWidget);
      expect(
        find.textContaining('已随安装包内置，无需下载'),
        findsOneWidget,
      );
      // 下载卡仍为两张，未因新增内置卡而改变。
      expect(find.byType(ModelDownloadCard), findsNWidgets(2));
    });

  group('ModelSetupPage Dialog 文案', () {
    testWidgets('DiskSpaceDialog 应 渲染 存储不足标题与所需/可用空间', (tester) async {
      await pumpDialog(
        tester,
        const DiskSpaceDialog(neededGb: '2.0', availableGb: '1.0'),
      );

      expect(find.text('存储空间不足'), findsOneWidget);
      expect(find.textContaining('下载模型需要 2.0 GB，当前可用 1.0 GB'),
          findsOneWidget);
    });

    testWidgets('BackgroundPauseDialog 应 渲染 后台暂停提示', (tester) async {
      await pumpDialog(tester, const BackgroundPauseDialog());

      expect(find.text('下载已暂停'), findsOneWidget);
      expect(find.textContaining('App 进入后台，下载已自动暂停'), findsOneWidget);
    });

    testWidgets('FirstAuthDialog 应 渲染 授权标题与双按钮', (tester) async {
      await pumpDialog(tester, const FirstAuthDialog());

      expect(find.text('启用 AI 智能回复'), findsOneWidget);
      expect(find.textContaining('AI 在设备本地运行，不上传任何消息'),
          findsOneWidget);
      expect(find.widgetWithText(FilledButton, '同意并启用'), findsOneWidget);
      expect(find.widgetWithText(TextButton, '暂不使用'), findsOneWidget);
    });

    testWidgets('CellularConfirmDialog 应 渲染 蜂窝确认文案与模型体积', (tester) async {
      await pumpDialog(
        tester,
        const CellularConfirmDialog(
          modelName: 'MiniCPM5-1B',
          size: '688MB',
        ),
      );

      expect(find.text('使用蜂窝网络下载？'), findsOneWidget);
      expect(find.textContaining('MiniCPM5-1B（688MB）'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, '继续下载'), findsOneWidget);
      expect(find.widgetWithText(TextButton, '取消'), findsOneWidget);
    });

    testWidgets('LargeFileRiskDialog 应 渲染 大文件风险提示', (tester) async {
      await pumpDialog(tester, const LargeFileRiskDialog());

      expect(find.text('大文件内存风险提示'), findsOneWidget);
      expect(find.textContaining('大于 2GB 的模型文件在加载时会占用大量内存'),
          findsOneWidget);
    });
  });

  group('ModelSetupPage 返回键根路由兜底', () {
    testWidgets('Supported 状态 根路由下 点击返回 应 跳首页（canPop=false 兜底）',
        (tester) async {
      final prefs = await SharedPreferences.getInstance();
      await pumpAtRoot(
        tester,
        setupState: const ModelSetupSupported(GpuBackend.cpu),
        extra: [
          modelDownloadNotifierProvider.overrideWith2(
            (id) => _FakeDownloadNotifier(const DownloadStatusIdle(), id),
          ),
          modelScanNotifierProvider
              .overrideWith(() => _FakeScanNotifier(const ModelScanIdle())),
          sharedPreferencesProvider.overrideWithValue(prefs),
        ],
      );

      // 根路由：无上一页，返回键仍可见。
      expect(find.byType(BackButton), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();

      // 兜底跳首页，而非无效 pop。
      expect(find.text('CONVERSATIONS_HOME'), findsOneWidget);
    });

    testWidgets('Unsupported 状态 根路由下 点击返回 应 跳首页（降级态 onBack 兜底）',
        (tester) async {
      await pumpAtRoot(
        tester,
        setupState: const ModelSetupUnsupported('缺少 NPU 加速单元'),
      );

      expect(find.byType(BackButton), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();

      // 降级态（_DegradeBody）onBack 同样兜底跳首页。
      expect(find.text('CONVERSATIONS_HOME'), findsOneWidget);
    });
  });

  group('ModelSetupPage 运行模式提示', () {
    testWidgets('CPU 模式 应 渲染 性能较慢提示（warning）', (tester) async {
      final prefs = await SharedPreferences.getInstance();

      await pumpPage(
        tester,
        extra: [
          modelSetupNotifierProvider.overrideWith(
            () => _FakeSetupNotifier(const ModelSetupSupported(GpuBackend.cpu)),
          ),
          modelDownloadNotifierProvider.overrideWith2(
            (id) => _FakeDownloadNotifier(const DownloadStatusIdle(), id),
          ),
          modelScanNotifierProvider
              .overrideWith(() => _FakeScanNotifier(const ModelScanIdle())),
          modelProviderProvider.overrideWith(
            () => _FakeModelProvider(
              const ModelProviderReady(
                aiEnabled: true,
                defaultModelId: 'minicpm5',
                downloadedIds: [],
              ),
              'minicpm5',
            ),
          ),
          sharedPreferencesProvider.overrideWithValue(prefs),
        ],
      );

      // CPU 降级模式：诚实告知用户推理速度较慢但可用。
      expect(find.textContaining('当前以 CPU 模式运行'), findsOneWidget);
    });

    testWidgets('GPU 加速模式 应 渲染 加速已启用提示（success）', (tester) async {
      final prefs = await SharedPreferences.getInstance();

      await pumpPage(
        tester,
        extra: [
          modelSetupNotifierProvider.overrideWith(
            () => _FakeSetupNotifier(const ModelSetupSupported(GpuBackend.vulkan)),
          ),
          modelDownloadNotifierProvider.overrideWith2(
            (id) => _FakeDownloadNotifier(const DownloadStatusIdle(), id),
          ),
          modelScanNotifierProvider
              .overrideWith(() => _FakeScanNotifier(const ModelScanIdle())),
          modelProviderProvider.overrideWith(
            () => _FakeModelProvider(
              const ModelProviderReady(
                aiEnabled: true,
                defaultModelId: 'minicpm5',
                downloadedIds: [],
              ),
              'minicpm5',
            ),
          ),
          sharedPreferencesProvider.overrideWithValue(prefs),
        ],
      );

      // GPU 加速模式：提示已启用、性能更佳。
      expect(find.textContaining('GPU 加速已启用'), findsOneWidget);
    });

    testWidgets('auto 后端 应 渲染 中性「已就绪」提示（info）', (tester) async {
      final prefs = await SharedPreferences.getInstance();

      await pumpPage(
        tester,
        extra: [
          modelSetupNotifierProvider.overrideWith(
            () => _FakeSetupNotifier(const ModelSetupSupported(GpuBackend.auto)),
          ),
          modelDownloadNotifierProvider.overrideWith2(
            (id) => _FakeDownloadNotifier(const DownloadStatusIdle(), id),
          ),
          modelScanNotifierProvider
              .overrideWith(() => _FakeScanNotifier(const ModelScanIdle())),
          modelProviderProvider.overrideWith(
            () => _FakeModelProvider(
              const ModelProviderReady(
                aiEnabled: true,
                defaultModelId: 'minicpm5',
                downloadedIds: [],
              ),
              'minicpm5',
            ),
          ),
          sharedPreferencesProvider.overrideWithValue(prefs),
        ],
      );

      // auto 后端：引擎将自动选后端，不应误报为 GPU 加速，也不应报 CPU 较慢。
      expect(find.textContaining('引擎将自动选择最优后端'), findsOneWidget);
      expect(find.textContaining('当前以 CPU 模式运行'), findsNothing);
      expect(find.textContaining('GPU 加速已启用'), findsNothing);
    });
  });
}
