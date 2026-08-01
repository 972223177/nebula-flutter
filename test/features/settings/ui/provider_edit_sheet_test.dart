import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/app_init.dart';
import 'package:nebula_flutter/core/services/llm/provider/cloud_provider.dart';
import 'package:nebula_flutter/core/services/llm/provider/cloud_provider_registry.dart';
import 'package:nebula_flutter/core/services/llm/provider/secure_provider_storage.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/features/settings/providers/cloud_provider_notifier.dart';
import 'package:nebula_flutter/features/settings/ui/provider_edit_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('API Key 输入框默认掩码，点击切换按钮可显示明文', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          cloudProviderRegistryProvider.overrideWithValue(
            CloudProviderRegistry(builtins: [_NoNetworkOpenAi()]),
          ),
          secureProviderStorageProvider.overrideWithValue(
            SecureProviderStorage(_FakeStore()),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: ProviderEditSheet(existing: null, initialType: null),
          ),
        ),
      ),
    );
    await tester.pump();

    final keyField = find.widgetWithText(TextFormField, 'API Key');
    expect(keyField, findsOneWidget);

    bool editableObscure() {
      final editable = find.descendant(of: keyField, matching: find.byType(EditableText));
      return tester.widget<EditableText>(editable).obscureText;
    }

    expect(editableObscure(), isTrue, reason: '初始应掩码');
    await tester.enterText(keyField, 'sk-test-secret');
    await tester.pump();
    await tester.tap(find.byIcon(Icons.visibility_outlined));
    await tester.pump();
    expect(editableObscure(), isFalse, reason: '点击眼睛应显示明文');
    await tester.tap(find.byIcon(Icons.visibility_off_outlined));
    await tester.pump();
    expect(editableObscure(), isTrue, reason: '再点应恢复掩码');
  });

  testWidgets('端点输入非 HTTPS 端点保存应被表单校验阻止（AR-1）', (tester) async {
    final registry = CloudProviderRegistry(builtins: [_NoNetworkOpenAi()]);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          cloudProviderRegistryProvider.overrideWithValue(registry),
          secureProviderStorageProvider.overrideWithValue(
            SecureProviderStorage(_FakeStore()),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: ProviderEditSheet(existing: null, initialType: null),
          ),
        ),
      ),
    );
    await tester.pump();

    // 填 API Key（必填）与非 HTTPS 端点。
    await tester.enterText(
      find.widgetWithText(TextFormField, 'API Key'),
      'sk-test',
    );
    await tester.pump();
    await tester.enterText(
      find.widgetWithText(TextFormField, '端点 URL'),
      'http://api.example.com/v1',
    );
    await tester.pump();

    // 点击保存 → 表单校验应阻止，显示 HTTPS 安全提示。
    await tester.tap(find.widgetWithText(FilledButton, '保存'));
    await tester.pump();

    expect(find.textContaining('HTTPS'), findsWidgets);

    // Registry 不应被写入（表单未通过）。
    expect(registry.configuredProviders(), isEmpty);
  });

  testWidgets('填写合法配置点击保存应调 saveProvider 写入 Registry', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    AppInit.debugSetPrefs(prefs);
    final registry = CloudProviderRegistry(builtins: [_NoNetworkOpenAi()]);
    final store = _FakeStore();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          cloudProviderRegistryProvider.overrideWithValue(registry),
          secureProviderStorageProvider.overrideWithValue(
            SecureProviderStorage(store),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: ProviderEditSheet(existing: null, initialType: null),
          ),
        ),
      ),
    );
    await tester.pump();

    // 填合法配置并保存。
    await tester.enterText(
      find.widgetWithText(TextFormField, 'API Key'),
      'sk-test-key',
    );
    await tester.pump();
    await tester.enterText(
      find.widgetWithText(TextFormField, '端点 URL'),
      'https://api.openai.com/v1',
    );
    await tester.pump();
    await tester.enterText(
      find.widgetWithText(TextFormField, '模型'),
      'gpt-4o',
    );
    await tester.pump();

    await tester.tap(find.widgetWithText(FilledButton, '保存'));
    await tester.pumpAndSettle();

    // Registry 写入 openai 配置元数据。
    final config = registry.configFor('openai');
    expect(config, isNotNull);
    expect(config!.endpoint, 'https://api.openai.com/v1');
    expect(config.modelName, 'gpt-4o');
    // Key 落安全存储。
    expect(store.writtenKeys, contains('provider_openai'));
  });
}

class _NoNetworkOpenAi implements CloudProvider {
  @override
  String get id => 'openai';
  @override
  String get name => 'OpenAI';
  @override
  String get defaultEndpoint => 'https://api.openai.com/v1';
  @override
  Future<TestResult> testConnection(ProviderConfig config) async =>
      const TestResult(ok: true, latency: Duration.zero);
  @override
  Future<List<CloudModelInfo>> listModels(ProviderConfig config) async => const [];
  @override
  LlmRuntime createRuntime(ProviderConfig config) => throw UnimplementedError();
  @override
  bool get supportsStructuredOutput => true;
}

class _FakeStore implements SecureKeyValueStore {
  final List<String> writtenKeys = [];

  @override
  Future<void> write(String key, String value) async {
    writtenKeys.add(key);
  }

  @override
  Future<String?> read(String key) async => null;
  @override
  Future<void> delete(String key) async {}
}
