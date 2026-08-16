// ToolsVersionHashStore 单测（外部服务工具列表缓存改造）。
//
// 覆盖：初始读持久化、update 更新 state + 落盘、clear 清空、空串归一化为 null。
//
// 命令铁律：本项目统一用 `flutter test`（禁止 `dart test`）。
library;

import 'package:fixnum/fixnum.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nebula_flutter/core/services/llm/tools_version_hash_store.dart';
import 'package:nebula_flutter/core/utils/providers.dart';
import 'package:nebula_flutter/generated/nebula/external/external_service.pb.dart';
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

    test('saveToolsResult 持久化、restoreToolsResult 可恢复（重启零拉取）', () {
      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);
      final store = container.read(toolsVersionHashStoreProvider.notifier);

      final result = ListToolsResult(
        tools: [
          Tool(
            name: 'web_search',
            title: '网页搜索',
            description: '搜索',
            category: 'search',
            inputSchema: '{"type":"object"}',
            outputSchema: '{"type":"object"}',
            riskLevel: RiskLevel.LOW,
            version: '1.0.0',
            requiresUserConsent: false,
          ),
        ],
        cacheTtlSeconds: Int64(300),
        versionHash: 'v1',
      );
      store.saveToolsResult(result);

      // 模拟 app 重启：新 container 从同一 prefs 恢复
      final container2 = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container2.dispose);
      final restored = container2.read(toolsVersionHashStoreProvider.notifier).restoreToolsResult();

      expect(restored, isNotNull);
      expect(restored!.versionHash, 'v1');
      expect(restored.tools, hasLength(1));
      expect(restored.tools.first.name, 'web_search');
    });

    test('无持久化工具列表 -> restoreToolsResult 返回 null', () {
      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);

      expect(
        container.read(toolsVersionHashStoreProvider.notifier).restoreToolsResult(),
        isNull,
      );
    });

    test('clear 同时清空持久化的工具列表', () {
      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);
      final store = container.read(toolsVersionHashStoreProvider.notifier);
      store.saveToolsResult(
        ListToolsResult(
          tools: [
            Tool(
              name: 'web_search',
              title: '网页搜索',
              description: '搜索',
              category: 'search',
              inputSchema: '{"type":"object"}',
              outputSchema: '{"type":"object"}',
              riskLevel: RiskLevel.LOW,
              version: '1.0.0',
              requiresUserConsent: false,
            ),
          ],
          cacheTtlSeconds: Int64(300),
          versionHash: 'v1',
        ),
      );

      store.clear();

      expect(prefs.containsKey(kToolsListResultKey), isFalse);
      expect(
        container.read(toolsVersionHashStoreProvider.notifier).restoreToolsResult(),
        isNull,
      );
    });
  });
}
