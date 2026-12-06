import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:llamadart/llamadart.dart';

import 'package:nebula_flutter/core/services/llm/llm_engine_channel.dart';
import 'package:nebula_flutter/core/services/llm/llm_providers.dart';
import 'package:nebula_flutter/core/services/llm/model_manager.dart';
import 'package:nebula_flutter/core/services/platform_capability/platform_capability_detector.dart';
import 'package:nebula_flutter/core/services/llm/model_setup_notifier.dart';
import 'package:nebula_flutter/features/model_management/data/models/model_info.dart';
import 'package:nebula_flutter/core/utils/providers.dart';
import 'package:nebula_flutter/core/services/llm/model_storage_repository.dart';
import 'package:nebula_flutter/features/model_management/providers/model_provider.dart';
import 'package:nebula_flutter/features/settings/providers/privacy_notifier.dart';
import 'package:nebula_flutter/core/theme/app_palette.dart';
import 'package:nebula_flutter/core/theme/app_theme.dart';
import 'package:nebula_flutter/features/settings/ui/settings_page.dart';

class FakeDetector extends PlatformCapabilityDetector {
  @override
  Future<int> getAvailableMemoryBytes() async => 8 * 1024 * 1024 * 1024;
}

class FakeLlmEngineChannel extends LlmEngineChannel {
  @override
  bool get isReady => false;
}

class FakeModelManager extends ModelManager {
  FakeModelManager()
    : super(
        FakeLlmEngineChannel(),
        FakeLlmEngineChannel(),
        FakeDetector(),
        // ModelStorageRepository 默认构造（无参）。
        // ignore: invalid_use_of_visible_for_testing_member
        ModelStorageRepository(),
      );
}

/// 设备能力检测源假实现：直接返回固定态，跳过父类 build() 的真实 detect() kickoff。
class FakeModelSetupNotifier extends ModelSetupNotifier {
  FakeModelSetupNotifier(this._state);
  final ModelSetupState _state;
  @override
  ModelSetupState build() => _state;
}

class FakeModelProvider extends ModelProvider {
  @override
  ModelProviderState build() => const ModelProviderReady(
    aiEnabled: false,
    defaultModelId: null,
    downloadedIds: [],
  );

  /// 测试桩：跳过父类的 `forceUnload`（依赖未初始化的 `_manager`），仅更新状态与
  /// pref，用于验证「暂不使用」分支闭环，避免 late 初始化错误。
  @override
  Future<void> disableAi() async {
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.setBool('ai_enabled_pref', false);
    state = const ModelProviderReady(
      aiEnabled: false,
      defaultModelId: null,
      downloadedIds: [],
    );
  }
}

/// 已下载 chat 模型（qwen3）的 ModelProvider 假实现，验证「已下载·待加载」回退文案。
class FakeModelProviderDownloaded extends ModelProvider {
  @override
  ModelProviderState build() => const ModelProviderReady(
    aiEnabled: false,
    defaultModelId: 'qwen3',
    downloadedIds: ['qwen3'],
  );

  @override
  Future<void> disableAi() async {
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.setBool('ai_enabled_pref', false);
    state = const ModelProviderReady(
      aiEnabled: false,
      defaultModelId: 'qwen3',
      downloadedIds: ['qwen3'],
    );
  }
}

/// 已加载模型（miniCPM5 / Metal）的 ModelManager 假实现，用于验证 UI-04 模型信息 subtitle。
class FakeModelManagerLoaded extends FakeModelManager {
  @override
  String? get loadedModelId => 'minicpm5';
  @override
  GpuBackend? get loadedBackend => GpuBackend.metal;
  @override
  ValueNotifier<ModelLoadStatus> get status =>
      ValueNotifier<ModelLoadStatus>(const ModelLoadStatusReady());
}

/// scope 外模型 id（自定义导入/不同映射）的 ModelManager 假实现，验证 MEDIUM-4 回退。
class FakeModelManagerCustomId extends FakeModelManager {
  FakeModelManagerCustomId(this.customId);
  final String customId;
  @override
  String? get loadedModelId => customId;
  @override
  GpuBackend? get loadedBackend => GpuBackend.metal;
  @override
  ValueNotifier<ModelLoadStatus> get status =>
      ValueNotifier<ModelLoadStatus>(const ModelLoadStatusReady());
}

/// 隐私 Notifier 假实现：load() 不触网，避免测试环境 post-frame 回调访问 gRPC；
/// 用静态计数验证「进入页面仅加载一次」（rebuild 不重复调用）。
class FakePrivacyNotifier extends PrivacyNotifier {
  static int loadCount = 0;
  @override
  Future<void> load() async {
    loadCount++;
  }
}

Future<ProviderScope> _scope({
  bool supported = false,
  ModelSetupState? setupState,
  ModelManager? modelManager,
  ModelProvider? modelProvider,
}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  // 设备能力以 modelSetupNotifierProvider 为 SSOT（与设置页生产代码一致，替换原本
  // 误用的占位 Provider）。supported 切换 Supported/Unsupported
  // 两套态；检测中用例直接用 setupState 直传。
  final setup =
      setupState ??
      (supported
          ? const ModelSetupSupported(GpuBackend.cpu)
          : const ModelSetupUnsupported('测试设备不支持'));
  return ProviderScope(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      modelSetupNotifierProvider.overrideWith(
        () => FakeModelSetupNotifier(setup),
      ),
      modelProviderProvider.overrideWith(
        () => modelProvider ?? FakeModelProvider(),
      ),
      privacyNotifierProvider.overrideWith(() => FakePrivacyNotifier()),
      modelManagerProvider.overrideWithValue(
        modelManager ?? FakeModelManager(),
      ),
    ],
    child: MaterialApp(theme: AppTheme.dark, home: const SettingsPage()),
  );
}

void main() {
  setUp(() => FakePrivacyNotifier.loadCount = 0);

  testWidgets('渲染 AI 智能回复 SwitchListTile 与内存占用条目', (tester) async {
    await tester.pumpWidget(await _scope());
    expect(find.text('AI 智能回复'), findsOneWidget);
    expect(find.text('未加载模型'), findsOneWidget);
    expect(find.text('模型管理'), findsOneWidget);
  });

  testWidgets('设置页 进入时 应 仅加载一次隐私配置（rebuild 不重复调用）', (tester) async {
    final scope = await _scope();
    await tester.pumpWidget(scope);
    await tester.pumpAndSettle();

    // 依赖变化触发多次 build 重入（切换主题），验证 load 不被重复注册。
    final container = ProviderScope.containerOf(
      tester.element(find.byType(SettingsPage)),
    );
    for (final m in const [
      ThemeMode.dark,
      ThemeMode.light,
      ThemeMode.system,
      ThemeMode.dark,
    ]) {
      container.read(themeProvider.notifier).setMode(m);
      await tester.pump();
    }
    await tester.pumpAndSettle();

    expect(FakePrivacyNotifier.loadCount, 1);
  });

  testWidgets('设备支持且首次开启时弹 FirstAuthDialog', (tester) async {
    await tester.pumpWidget(await _scope(supported: true));
    await tester.tap(find.byKey(const Key('aiEnabledSwitch')));
    await tester.pumpAndSettle();
    expect(find.text('启用 AI 智能回复'), findsOneWidget);
  });

  testWidgets('模型信息条目（loaded）：subtitle 含 metaLine + 后端·状态', (tester) async {
    await tester.pumpWidget(
      await _scope(supported: true, modelManager: FakeModelManagerLoaded()),
    );
    expect(find.text('模型信息'), findsOneWidget);
    final meta = kModelScopeModels
        .firstWhere((m) => m.id == 'minicpm5')
        .metaLine;
    expect(find.textContaining(meta), findsOneWidget);
    expect(find.textContaining('metal · 已就绪'), findsOneWidget);
  });

  testWidgets('模型信息条目（scope 外 id）：回退显示原始 id 而非"未加载模型"', (tester) async {
    await tester.pumpWidget(
      await _scope(
        supported: true,
        modelManager: FakeModelManagerCustomId('custom_model'),
      ),
    );
    expect(find.textContaining('custom_model'), findsOneWidget);
    expect(find.text('未加载模型'), findsNothing);
  });

  testWidgets('设备能力检测中时 应 显示"正在检测设备能力…"且开关置灰', (tester) async {
    await tester.pumpWidget(
      await _scope(setupState: const ModelSetupChecking()),
    );
    expect(find.text('正在检测设备能力…'), findsOneWidget);
    final tile = tester.widget<Switch>(
      find.byKey(const Key('aiEnabledSwitch')),
    );
    expect(tile.onChanged, isNull);
  });

  testWidgets('模型信息条目（已下载未加载）：subtitle 含 已下载·待加载', (tester) async {
    await tester.pumpWidget(
      await _scope(
        supported: true,
        modelManager: FakeModelManager(),
        modelProvider: FakeModelProviderDownloaded(),
      ),
    );
    expect(find.textContaining('已下载 · 待加载'), findsOneWidget);
  });

  testWidgets('设备不支持时 AI 开关置灰（Switch.onChanged 为 null）', (tester) async {
    await tester.pumpWidget(await _scope(supported: false));
    final tile = tester.widget<Switch>(
      find.byKey(const Key('aiEnabledSwitch')),
    );
    expect(tile.onChanged, isNull);
  });

  testWidgets('首次开启确认「同意并启用」后开关立即生效（enableAi 被调用，aiEnabled=true）', (
    tester,
  ) async {
    final scope = await _scope(supported: true);
    await tester.pumpWidget(scope);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(SettingsPage)),
    );

    // 初始：AI 关闭
    expect(container.read(modelProviderProvider), isA<ModelProviderReady>());
    expect(
      (container.read(modelProviderProvider) as ModelProviderReady).aiEnabled,
      isFalse,
    );

    // 点击开关 → 弹首次授权 Dialog
    await tester.tap(find.byKey(const Key('aiEnabledSwitch')));
    await tester.pumpAndSettle();
    expect(find.text('启用 AI 智能回复'), findsOneWidget);

    // 确认「同意并启用」→ 开关显式 enableAi，立即生效且 UI 同步开启
    await tester.tap(find.widgetWithText(FilledButton, '同意并启用'));
    await tester.pumpAndSettle();

    final state = container.read(modelProviderProvider);
    expect(state, isA<ModelProviderReady>());
    expect((state as ModelProviderReady).aiEnabled, isTrue);
    final tile = tester.widget<Switch>(
      find.byKey(const Key('aiEnabledSwitch')),
    );
    expect(tile.value, isTrue);
  });

  testWidgets('首次开启点「暂不使用」后开关保持关闭并记录拒绝（disableAi 被调用）', (tester) async {
    final scope = await _scope(supported: true);
    await tester.pumpWidget(scope);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(SettingsPage)),
    );

    await tester.tap(find.byKey(const Key('aiEnabledSwitch')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, '暂不使用'));
    await tester.pumpAndSettle();

    // 开关未启用、UI 保持关闭
    final state = container.read(modelProviderProvider);
    expect(state, isA<ModelProviderReady>());
    expect((state as ModelProviderReady).aiEnabled, isFalse);
    final tile = tester.widget<Switch>(
      find.byKey(const Key('aiEnabledSwitch')),
    );
    expect(tile.value, isFalse);
    // 记录拒绝，避免下次进入重复弹窗（与原弹窗内 disableAi 行为一致）
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('ai_enabled_pref'), isFalse);
  });

  testWidgets('设置项按「外观/隐私/AI/调试」分组展示标题', (tester) async {
    await tester.pumpWidget(await _scope(supported: true));
    expect(find.text('外观'), findsOneWidget);
    expect(find.text('隐私'), findsOneWidget);
    expect(find.text('AI'), findsOneWidget);
    // 「调试」分组为 debug-only，测试环境（kDebugMode==false）下不渲染，跳过断言。
    // 分组下核心开关仍渲染
    expect(find.text('AI 智能回复'), findsOneWidget);
    expect(find.text('禁用聊天记录上下文'), findsOneWidget);
  });

  testWidgets('切换开关后给出 SnackBar 成功反馈（P2-2）', (tester) async {
    final scope = await _scope(supported: true);
    await tester.pumpWidget(scope);

    // 首次开启 AI：弹窗 → 同意并启用 → 反馈
    await tester.tap(find.byKey(const Key('aiEnabledSwitch')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '同意并启用'));
    await tester.pumpAndSettle();
    expect(find.text('已开启 AI 智能回复'), findsOneWidget);

    // 开启「禁用聊天记录上下文」（此时 AI 已开，开关可用）→ 反馈
    // plan 极光主题 C：原 SwitchListTile 改为 NebulaListTile+Switch，
    // NebulaListTile.onTap 同步转发到 _onContextToggle，整行可点击
    // 触发与原 SwitchListTile 等价的行为。
    // 外观分组新增「主题色」后该行落在测试视口下方，先滚动到可见再点。
    await tester.ensureVisible(find.text('禁用聊天记录上下文'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('禁用聊天记录上下文'));
    await tester.pumpAndSettle();
    expect(find.text('已禁用聊天记录上下文'), findsOneWidget);

    // 关闭 AI：直接 disableAi → 反馈（开关同样需先滚动回可见区）
    final aiSwitch = find.byKey(const Key('aiEnabledSwitch'));
    await tester.ensureVisible(aiSwitch);
    await tester.pumpAndSettle();
    await tester.tap(aiSwitch);
    await tester.pumpAndSettle();
    expect(find.text('已关闭 AI 智能回复'), findsOneWidget);
  });

  testWidgets('外观 · 主题色 应 展示当前色板并切换生效 + 持久化', (tester) async {
    await tester.pumpWidget(await _scope(supported: true));
    final container = ProviderScope.containerOf(
      tester.element(find.byType(SettingsPage)),
    );

    // 默认 aurora，副标题显示「极光」
    expect(find.text('主题色'), findsOneWidget);
    expect(find.text(AppPalette.aurora.label), findsOneWidget);

    await tester.tap(find.text('主题色'));
    await tester.pumpAndSettle();
    expect(find.text('选择主题色'), findsOneWidget);
    for (final palette in AppPalette.values) {
      expect(find.text(palette.label), findsWidgets);
    }

    // sheet 内 4 项超出 9/16 屏高，末项需滚动到可见后再点（列表体可滚动）。
    final mossItem = find.text(AppPalette.moss.label).last;
    await tester.ensureVisible(mossItem);
    await tester.pumpAndSettle();
    await tester.tap(mossItem);
    await tester.pumpAndSettle();

    expect(container.read(paletteProvider), AppPalette.moss);
    expect(find.text(AppPalette.moss.label), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('app_palette_id'), AppPalette.moss.id);
  });
}
