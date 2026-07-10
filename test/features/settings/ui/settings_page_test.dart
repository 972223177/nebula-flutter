import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:nebula_flutter/core/services/llm/llm_capability.dart';
import 'package:nebula_flutter/core/services/llm/llm_engine_channel.dart';
import 'package:nebula_flutter/core/services/llm/llm_providers.dart';
import 'package:nebula_flutter/core/services/llm/model_manager.dart';
import 'package:nebula_flutter/core/services/platform_capability/platform_capability_detector.dart';
import 'package:nebula_flutter/features/model_management/data/models/model_info.dart';
import 'package:nebula_flutter/core/utils/providers.dart';
import 'package:nebula_flutter/features/model_management/data/repositories/model_storage_repository.dart';
import 'package:nebula_flutter/features/model_management/providers/model_provider.dart';
import 'package:nebula_flutter/features/settings/providers/privacy_notifier.dart';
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

class FakeModelProvider extends ModelProvider {
  @override
  ModelProviderState build() =>
      const ModelProviderReady(aiEnabled: false, defaultModelId: null, downloadedIds: []);
}

/// 已加载模型（miniCPM5 / Metal）的 ModelManager 假实现，用于验证 UI-04 模型信息 subtitle。
class FakeModelManagerLoaded extends FakeModelManager {
  @override
  String? get loadedModelId => 'minicpm5';
  @override
  String? get loadedBackend => 'Metal';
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
  String? get loadedBackend => 'Metal';
  @override
  ValueNotifier<ModelLoadStatus> get status =>
      ValueNotifier<ModelLoadStatus>(const ModelLoadStatusReady());
}

/// 隐私 Notifier 假实现：load() 不触网，避免测试环境 post-frame 回调访问 gRPC。
class FakePrivacyNotifier extends PrivacyNotifier {
  @override
  Future<void> load() async {}
}

Future<ProviderScope> _scope({
  bool supported = false,
  ModelManager? modelManager,
}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  return ProviderScope(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      llmCapabilityStatusProvider
          .overrideWithValue(supported ? LlmCapabilityStatus.supported : LlmCapabilityStatus.unknown),
      modelProviderProvider.overrideWith(() => FakeModelProvider()),
      privacyNotifierProvider.overrideWith(() => FakePrivacyNotifier()),
      modelManagerProvider.overrideWithValue(modelManager ?? FakeModelManager()),
    ],
    child: const MaterialApp(home: SettingsPage()),
  );
}

void main() {
  testWidgets('渲染 AI 智能回复 SwitchListTile 与内存占用条目', (tester) async {
    await tester.pumpWidget(await _scope());
    expect(find.text('AI 智能回复'), findsOneWidget);
    expect(find.text('未加载模型'), findsOneWidget);
    expect(find.text('模型管理'), findsOneWidget);
  });

  testWidgets('设备支持且首次开启时弹 FirstAuthDialog', (tester) async {
    await tester.pumpWidget(await _scope(supported: true));
    await tester.tap(find.byKey(const Key('aiEnabledSwitch')));
    await tester.pumpAndSettle();
    expect(find.text('启用 AI 智能回复'), findsOneWidget);
  });

  testWidgets('模型信息条目（loaded）：subtitle 含 metaLine + 后端·状态', (tester) async {
    await tester.pumpWidget(await _scope(
      supported: true,
      modelManager: FakeModelManagerLoaded(),
    ));
    expect(find.text('模型信息'), findsOneWidget);
    final meta = kModelScopeModels.firstWhere((m) => m.id == 'minicpm5').metaLine;
    expect(find.textContaining(meta), findsOneWidget);
    expect(find.textContaining('Metal · 已就绪'), findsOneWidget);
  });

  testWidgets('模型信息条目（scope 外 id）：回退显示原始 id 而非"未加载模型"', (tester) async {
    await tester.pumpWidget(await _scope(
      supported: true,
      modelManager: FakeModelManagerCustomId('custom_model'),
    ));
    expect(find.textContaining('custom_model'), findsOneWidget);
    expect(find.text('未加载模型'), findsNothing);
  });

  testWidgets('设备不支持时 AI 开关置灰（SwitchListTile.onChanged 为 null）', (tester) async {
    await tester.pumpWidget(await _scope(supported: false));
    final tile = tester.widget<SwitchListTile>(find.byKey(const Key('aiEnabledSwitch')));
    expect(tile.onChanged, isNull);
  });
}
