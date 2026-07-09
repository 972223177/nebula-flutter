import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:nebula_flutter/core/services/llm/llm_capability.dart';
import 'package:nebula_flutter/core/services/llm/llm_engine_channel.dart';
import 'package:nebula_flutter/core/services/llm/llm_providers.dart';
import 'package:nebula_flutter/core/services/llm/model_manager.dart';
import 'package:nebula_flutter/core/services/platform_capability/platform_capability_detector.dart';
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

/// 隐私 Notifier 假实现：load() 不触网，避免测试环境 post-frame 回调访问 gRPC。
class FakePrivacyNotifier extends PrivacyNotifier {
  @override
  Future<void> load() async {}
}

Future<ProviderScope> _scope({bool supported = false}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  return ProviderScope(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      llmCapabilityStatusProvider
          .overrideWithValue(supported ? LlmCapabilityStatus.supported : LlmCapabilityStatus.unknown),
      modelProviderProvider.overrideWith(() => FakeModelProvider()),
      privacyNotifierProvider.overrideWith(() => FakePrivacyNotifier()),
      modelManagerProvider.overrideWithValue(FakeModelManager()),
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
    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    expect(find.text('启用 AI 智能回复'), findsOneWidget);
  });
}
