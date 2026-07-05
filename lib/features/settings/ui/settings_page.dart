import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/nebula_sheet.dart';
import '../../../generated/nebula/user/user.pbenum.dart';
import '../providers/privacy_notifier.dart';
import 'server_clock_debug_section.dart';

/// 设置页（主题切换 + 好友申请模式 + 调试面板）。
class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeProvider);
    final approvalMode = ref.watch(privacyNotifierProvider);

    // 进入页面时从服务端加载当前隐私配置
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(privacyNotifierProvider.notifier).load();
    });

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
          // ── 好友申请模式 ──
          ListTile(
            leading: const Icon(Icons.person_add_alt),
            title: const Text('好友申请模式'),
            subtitle: Text(_approvalLabel(approvalMode)),
            onTap: () => _showApprovalPicker(context, ref, approvalMode),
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

  String _approvalLabel(FriendApprovalMode mode) => switch (mode) {
        FriendApprovalMode.WAIT_APPROVAL => '等待同意',
        FriendApprovalMode.AUTO_ACCEPT => '自动接受',
        FriendApprovalMode.AUTO_REJECT => '自动拒绝',
        _ => '等待同意',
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

  Future<void> _showApprovalPicker(
      BuildContext context, WidgetRef ref, FriendApprovalMode current) async {
    await NebulaSheet.singleSelectAsync<FriendApprovalMode>(
      context,
      title: '好友申请',
      initial: current,
      values: const [
        ('等待同意', FriendApprovalMode.WAIT_APPROVAL),
        ('自动接受', FriendApprovalMode.AUTO_ACCEPT),
        ('自动拒绝', FriendApprovalMode.AUTO_REJECT),
      ],
      onSelect: (selected) async {
        await ref.read(privacyNotifierProvider.notifier).setMode(selected);
      },
    );
  }

}
