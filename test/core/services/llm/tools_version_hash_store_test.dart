// ToolsVersionHashStore 单测（外部服务工具列表缓存改造）。
//
// 覆盖：初始读持久化、update 更新 state + 落盘、clear 清空、空串归一化为 null。
//
// 命令铁律：本项目统一用 `flutter test`（禁止 `dart test`）。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/llm/tools_version_hash_store.dart';
import 'package:nebula_flutter/core/utils/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  group('ToolsVersionHashStore', () {
    test('初始无持久化值 -> state 为 null', () {
      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);

      expect(container.read(toolsVersionHashStoreProvider), isNull);
    });

    test('update 更新 state 并持久化', () {
      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);

      container.read(toolsVersionHashStoreProvider.notifier).update('hash-v1');

      expect(container.read(toolsVersionHashStoreProvider), 'hash-v1');
      expect(prefs.getString(kToolsVersionHashKey), 'hash-v1');
    });

    test('从持久化恢复初始值', () {
      prefs.setString(kToolsVersionHashKey, 'hash-restored');
      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);

      expect(container.read(toolsVersionHashStoreProvider), 'hash-restored');
    });

    test('空串归一化为 null 且不落盘空值', () {
      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);

      container.read(toolsVersionHashStoreProvider.notifier).update('');

      expect(container.read(toolsVersionHashStoreProvider), isNull);
      expect(prefs.getString(kToolsVersionHashKey), isNull);
    });

    test('clear 清空 hash 并删除持久化 key', () {
      prefs.setString(kToolsVersionHashKey, 'hash-v1');
      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);
      container.read(toolsVersionHashStoreProvider); // 触发 build 读持久化

      container.read(toolsVersionHashStoreProvider.notifier).clear();

      expect(container.read(toolsVersionHashStoreProvider), isNull);
      expect(prefs.containsKey(kToolsVersionHashKey), isFalse);
    });
  });
}
