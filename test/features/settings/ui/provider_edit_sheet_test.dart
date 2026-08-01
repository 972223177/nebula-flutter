import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/llm/provider/cloud_provider.dart';
import 'package:nebula_flutter/core/services/llm/provider/cloud_provider_registry.dart';
import 'package:nebula_flutter/core/services/llm/provider/secure_provider_storage.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_runtime.dart';
import 'package:nebula_flutter/features/settings/providers/cloud_provider_notifier.dart';
import 'package:nebula_flutter/features/settings/ui/provider_edit_sheet.dart';

void main() {
  testWidgets('API Key 输入框默认掩码，点击切换按钮可显示明文', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          cloudProviderRegistryProvider.overrideWithValue(
            CloudProviderRegistry(builtins: [_NoNetworkOpenAi()]),
          ),
          secureProviderStorageProvider.overrideWithValue(
            const SecureProviderStorage(_FakeStore()),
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
  const _FakeStore();
  @override
  Future<void> write(String key, String value) async {}
  @override
  Future<String?> read(String key) async => null;
  @override
  Future<void> delete(String key) async {}
}
