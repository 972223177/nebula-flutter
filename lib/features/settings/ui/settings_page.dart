import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/nebula_sheet.dart';
import 'server_clock_debug_section.dart';

/// 设置页（主题切换 + 调试面板）。
class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: ListView(
        children: [
          // ── 主题切换 ──
          ListTile(
            leading: const Icon(Icons.dark_mode),
            title: const Text('主题模式'),
            subtitle: Text(_themeLabel(themeMode)),
            onTap: () => _showThemePicker(context, ref, themeMode),
          ),
          const Divider(height: 1),
          // ── ServerClock 调试(仅 debug 模式可见)──
          // 内部用 kDebugMode 守卫,release 包整段不渲染
          const ServerClockDebugSection(),
        ],
      ),
    );
  }

  String _themeLabel(ThemeMode mode) => switch (mode) {
        ThemeMode.system => '跟随系统',
        ThemeMode.light => '浅色',
        ThemeMode.dark => '深色',
      };

  Future<void> _showThemePicker(
      BuildContext context, WidgetRef ref, ThemeMode current) async {
    final mode = await NebulaSheet.singleSelect<ThemeMode>(
      context,
      title: '选择主题',
      initial: current,
      values: const [
        ('跟随系统', ThemeMode.system),
        ('浅色', ThemeMode.light),
        ('深色', ThemeMode.dark),
      ],
    );
    if (mode != null) {
      ref.read(themeProvider.notifier).setMode(mode);
    }
  }

}
