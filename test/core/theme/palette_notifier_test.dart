import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:nebula_flutter/core/theme/app_palette.dart';
import 'package:nebula_flutter/core/theme/app_theme.dart';
import 'package:nebula_flutter/core/utils/providers.dart';

/// `PaletteNotifier` 持久化 / 容错单测。
///
/// 覆盖：无持久化记录 → 默认 aurora；已持久化 id → 还原；未知 id（旧版本
/// 遗留 / 手改 SharedPreferences / 色板被下线）→ 回退 aurora 不抛异常；
/// `setPalette` 立即生效且落盘。
void main() {
  const String prefsKey = 'app_palette_id';

  Future<SharedPreferences> newPrefs(Map<String, Object> initial) async {
    SharedPreferences.setMockInitialValues(initial);
    return SharedPreferences.getInstance();
  }

  ProviderContainer containerWith(SharedPreferences prefs) {
    final container = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);
    return container;
  }

  group('PaletteNotifier build', () {
    test('无持久化记录 应 回退 aurora', () async {
      final prefs = await newPrefs(<String, Object>{});
      final container = containerWith(prefs);

      expect(container.read(paletteProvider), AppPalette.aurora);
    });

    test('已持久化合法 id 应 还原对应色板', () async {
      final prefs = await newPrefs(<String, Object>{prefsKey: 'moss'});
      final container = containerWith(prefs);

      expect(container.read(paletteProvider), AppPalette.moss);
    });

    test('未知 id 应 回退 aurora 且不抛异常', () async {
      final prefs = await newPrefs(<String, Object>{prefsKey: 'sunset-removed'});
      final container = containerWith(prefs);

      expect(container.read(paletteProvider), AppPalette.aurora);
    });

    test('空字符串 id 应 回退 aurora', () async {
      final prefs = await newPrefs(<String, Object>{prefsKey: ''});
      final container = containerWith(prefs);

      expect(container.read(paletteProvider), AppPalette.aurora);
    });
  });

  group('PaletteNotifier setPalette', () {
    test('切换应 立即更新 state 并落盘', () async {
      final prefs = await newPrefs(<String, Object>{});
      final container = containerWith(prefs);

      container.read(paletteProvider.notifier).setPalette(AppPalette.ink);

      expect(container.read(paletteProvider), AppPalette.ink);
      expect(prefs.getString(prefsKey), 'ink');
    });

    test('切换后重建容器 应 读回同一色板（模拟重启）', () async {
      final prefs = await newPrefs(<String, Object>{});
      containerWith(prefs)
          .read(paletteProvider.notifier)
          .setPalette(AppPalette.graphite);

      final restarted = containerWith(prefs);
      expect(restarted.read(paletteProvider), AppPalette.graphite);
    });
  });
}
