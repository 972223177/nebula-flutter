import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../auth/providers/auth_provider.dart';

/// 设置页（主题切换、语言、登出）。
class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeProvider);
    final locale = ref.watch(localeProvider);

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
          // ── 语言切换 ──
          ListTile(
            leading: const Icon(Icons.language),
            title: const Text('语言'),
            subtitle: Text(_localeLabel(locale)),
            onTap: () => _showLocalePicker(context, ref, locale),
          ),
          const Divider(),
          // ── 登出 ──
          ListTile(
            leading: Icon(Icons.logout, color: Theme.of(context).colorScheme.error),
            title: Text('退出登录',
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
            onTap: () => _confirmLogout(context, ref),
          ),
        ],
      ),
    );
  }

  String _themeLabel(ThemeMode mode) => switch (mode) {
        ThemeMode.system => '跟随系统',
        ThemeMode.light => '浅色',
        ThemeMode.dark => '深色',
      };

  String _localeLabel(Locale? locale) => switch (locale?.languageCode) {
        'zh' => '中文',
        'en' => 'English',
        _ => '跟随系统',
      };

  void _showThemePicker(BuildContext context, WidgetRef ref, ThemeMode current) {
    showModalBottomSheet(
      context: context,
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.brightness_auto),
            title: const Text('跟随系统'),
            trailing: current == ThemeMode.system ? const Icon(Icons.check) : null,
            onTap: () {
              ref.read(themeProvider.notifier).setMode(ThemeMode.system);
              Navigator.pop(ctx);
            },
          ),
          ListTile(
            leading: const Icon(Icons.light_mode),
            title: const Text('浅色'),
            trailing: current == ThemeMode.light ? const Icon(Icons.check) : null,
            onTap: () {
              ref.read(themeProvider.notifier).setMode(ThemeMode.light);
              Navigator.pop(ctx);
            },
          ),
          ListTile(
            leading: const Icon(Icons.dark_mode),
            title: const Text('深色'),
            trailing: current == ThemeMode.dark ? const Icon(Icons.check) : null,
            onTap: () {
              ref.read(themeProvider.notifier).setMode(ThemeMode.dark);
              Navigator.pop(ctx);
            },
          ),
        ],
      ),
    );
  }

  void _showLocalePicker(
      BuildContext context, WidgetRef ref, Locale? current) {
    showModalBottomSheet(
      context: context,
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.brightness_auto),
            title: const Text('跟随系统'),
            trailing:
                current == null ? const Icon(Icons.check) : null,
            onTap: () {
              ref.read(localeProvider.notifier).setLocale(null);
              Navigator.pop(ctx);
            },
          ),
          ListTile(
            leading: const Text('🇨🇳'),
            title: const Text('中文'),
            trailing: current?.languageCode == 'zh'
                ? const Icon(Icons.check)
                : null,
            onTap: () {
              ref.read(localeProvider.notifier).setLocale(const Locale('zh'));
              Navigator.pop(ctx);
            },
          ),
          ListTile(
            leading: const Text('🇺🇸'),
            title: const Text('English'),
            trailing: current?.languageCode == 'en'
                ? const Icon(Icons.check)
                : null,
            onTap: () {
              ref.read(localeProvider.notifier).setLocale(const Locale('en'));
              Navigator.pop(ctx);
            },
          ),
        ],
      ),
    );
  }

  void _confirmLogout(BuildContext context, WidgetRef ref) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('退出登录'),
        content: const Text('确定要退出登录吗？'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              ref.read(authNotifierProvider.notifier).logout();
            },
            child: Text('退出',
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ),
        ],
      ),
    );
  }
}
