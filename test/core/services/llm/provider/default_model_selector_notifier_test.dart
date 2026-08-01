import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/app_init.dart';
import 'package:nebula_flutter/core/services/llm/provider/default_model_selector.dart';
import 'package:nebula_flutter/core/services/llm/provider/default_model_selector_notifier.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    AppInit.debugSetPrefs(await SharedPreferences.getInstance());
  });

  ProviderContainer createContainer() {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    return container;
  }

  group('DefaultModelSelectorNotifier', () {
    test('初始 state 应为默认 localOnly', () {
      final container = createContainer();
      final selector =
          container.read(defaultModelSelectorProvider);
      expect(selector.mode, ModelSelectionMode.localOnly);
    });

    test('setMode 应更新并落盘', () async {
      final container = createContainer();
      container
          .read(defaultModelSelectorProvider.notifier)
          .setMode(ModelSelectionMode.adaptive);
      expect(
        container.read(defaultModelSelectorProvider).mode,
        ModelSelectionMode.adaptive,
      );

      // 落盘值应为 adaptive（验证持久化 JSON）。
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(kDefaultModelSelectorKey);
      expect(raw, isNotNull);
      final restored =
          DefaultModelSelector.fromJson(jsonDecode(raw!) as Map<String, dynamic>);
      expect(restored.mode, ModelSelectionMode.adaptive);
    });

    test('setCloudTarget 应切到 specificCloud 并记录目标', () {
      final container = createContainer();
      container
          .read(defaultModelSelectorProvider.notifier)
          .setCloudTarget('openai', 'gpt-4o');
      final selector = container.read(defaultModelSelectorProvider);
      expect(selector.mode, ModelSelectionMode.specificCloud);
      expect(selector.cloudProviderId, 'openai');
      expect(selector.cloudModelName, 'gpt-4o');
    });

    test('存储损坏应回退默认不抛', () async {
      SharedPreferences.setMockInitialValues(
        {kDefaultModelSelectorKey: 'not-valid-json'},
      );
      AppInit.debugSetPrefs(await SharedPreferences.getInstance());
      final container = createContainer();
      final selector = container.read(defaultModelSelectorProvider);
      expect(selector.mode, ModelSelectionMode.localOnly);
    });
  });
}
