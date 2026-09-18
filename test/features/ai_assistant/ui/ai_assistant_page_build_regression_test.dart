/// 回归：AiAssistantPage 首次 build 不应抛「setState during build」竞态。
///
/// 2026-08-15 真机实测：always cloud 下进入 AI 助手页，`activeLlmRuntimeProvider`
/// resolve 撞进页面 build 帧，`ref.listen` 回调里 `_buildAgentHub` 的
/// `ref.read(localLlmResourceManagerProvider)` **首次**构建该 provider（含 OOM
/// 监控副作用）触发 setValue 传播 → UncontrolledProviderScope 在 build 期被
/// markNeedsBuild → 抛「UncontrolledProviderScope cannot be marked as needing
/// to build」。修复：`_seedAndInit` 提前 `ref.read(localLlmResourceManagerProvider)`
/// 预热，使其在 build 帧外首建，listen 回调不再首建。
library;

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/llm/approval/approval_manager.dart';
import 'package:nebula_flutter/core/services/llm/llm_engine_channel.dart';
import 'package:nebula_flutter/core/services/llm/llm_providers.dart';
import 'package:nebula_flutter/core/services/llm/external/external_query_repository.dart'
    show ExternalServiceGateway, externalServiceRepositoryProvider;
import 'package:nebula_flutter/core/services/llm/model_manager.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/core/services/llm/schema/schema_node.dart';
import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/core/services/local/database_provider.dart';
import 'package:nebula_flutter/core/services/platform_capability/platform_capability_detector.dart';
import 'package:nebula_flutter/core/utils/providers.dart';
import 'package:nebula_flutter/features/ai/providers/smart_reply_service_provider.dart'
    show approvalManagerProvider;
import 'package:nebula_flutter/features/ai_assistant/ui/ai_assistant_page.dart';
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart'
    show tokenManagerProvider;
import 'package:nebula_flutter/core/services/auth/token_manager.dart';
import 'package:nebula_flutter/core/services/llm/model_storage_repository.dart';
import 'package:nebula_flutter/core/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
  bool get isReady => true;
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

/// 云端 runtime（isLocal=false）：模拟 always cloud 下 activeLlmRuntimeProvider
/// 正常 resolve，触发 listen 回调重建 AgentHub。
class _FakeLlmRuntime extends LlmRuntime {
  const _FakeLlmRuntime();
  @override
  bool get isLocal => false;
  @override
  void cancel() {}
  @override
  Stream<String> generate({
    required List<ChatMessage> messages,
    SchemaNode? outputSchema,
    int maxTokens = 256,
    double temp = 0.3,
    double penalty = 1.2,
  }) async* {
    yield '{"type":"finish","text":"你好"}';
  }
}

class _FakeExternalService implements ExternalServiceGateway {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('AiAssistantPage 首次 build 应无「setState during build」竞态',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = AppDatabase(NativeDatabase.memory());
    final container = ProviderContainer(overrides: [
      appDatabaseProvider.overrideWithValue(db),
      tokenManagerProvider.overrideWithValue(_FakeTokenManager()),
      modelManagerProvider.overrideWithValue(_FakeModelManager()),
      externalServiceRepositoryProvider
          .overrideWithValue(_FakeExternalService()),
      activeLlmRuntimeProvider
          .overrideWith((ref) async => const _FakeLlmRuntime()),
      sharedPreferencesProvider.overrideWithValue(prefs),
      approvalManagerProvider
          .overrideWithValue(ApprovalManager(trustAll: true)),
    ]);

    // 进入页面：触发 notifier.build() → _seedAndInit()（经 isCloudRuntime 触发
    // activeLlmRuntimeProvider resolve → listen 回调重建 AgentHub）。
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        // AI 页已 shell 化（不自带 Scaffold/AppBar，由 HomePage 提供）：测试需补 Scaffold 祖先。
        child: MaterialApp(
          theme: AppTheme.dark,
          home: const Scaffold(body: AiAssistantPage()),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));

    // 若 build 期 setState 竞态未修复，pumpWidget/pump 会抛 FlutterError：
    // "UncontrolledProviderScope cannot be marked as needing to build"。
    expect(tester.takeException(), isNull);

    // 必须在 body 内（而非 addTearDown）显式 dispose：默认 localLlmResourceManagerProvider
    // 的 OomMonitor 有 2s 轮询 Timer，Flutter test 的 Timer 检查（_verifyInvariants）
    // 先于 addTearDown 执行，addTearDown 里 dispose 太晚 → 残留 Timer 报错。
    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
    await db.close();
  });
}
