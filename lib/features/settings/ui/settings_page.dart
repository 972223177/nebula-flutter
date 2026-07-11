import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/route_paths.dart';
import '../../../core/services/llm/llm_capability.dart';
import '../../../core/services/llm/llm_providers.dart';
import '../../../core/services/llm/model_manager.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/providers.dart';
import '../../../core/widgets/nebula_sheet.dart';
import '../../../features/model_management/data/models/model_info.dart';
import '../../../features/model_management/providers/model_provider.dart';
import '../../../features/model_management/ui/dialogs/first_auth_dialog.dart';
import '../../ai/providers/ai_context_pref_provider.dart';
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
    final scheme = Theme.of(context).colorScheme;
    final aiState = ref.watch(modelProviderProvider);
    final aiEnabled =
        aiState is ModelProviderReady ? aiState.aiEnabled : false;
    final capStatus = ref.watch(llmCapabilityStatusProvider);
    final aiSupported = capStatus == LlmCapabilityStatus.supported;
    final disableCtx = ref.watch(aiContextPrefProvider);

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
          // ── AI 智能回复 ──
          SwitchListTile(
            key: const Key('aiEnabledSwitch'),
            secondary: Icon(Icons.auto_awesome, color: scheme.onSurfaceVariant),
            title: const Text('AI 智能回复'),
            subtitle: Text(
              aiSupported ? '在设备本地运行，不上传消息' : '当前设备不支持 AI 推理',
            ),
            activeThumbColor: scheme.primary,
            value: aiEnabled,
            onChanged: aiSupported ? (v) => _onAiToggle(context, ref, v) : null,
          ),
          const Divider(height: 1),
          // ── 禁用聊天记录上下文 ──（b1 / E4）
          SwitchListTile(
            secondary: Icon(
              Icons.chat_bubble_outline,
              color: scheme.onSurfaceVariant,
            ),
            title: const Text('禁用聊天记录上下文'),
            subtitle: const Text('开启后「建议」不可用，润色也不读取聊天记录'),
            activeThumbColor: scheme.primary,
            value: disableCtx,
            onChanged: aiEnabled
                ? (v) => ref.read(aiContextPrefProvider.notifier).setDisabled(v)
                : null,
          ),
          const Divider(height: 1),
          ListTile(
            leading: Icon(Icons.memory, color: scheme.onSurfaceVariant),
            title: const Text('模型信息'),
            subtitle: Text(_modelInfoText(ref.watch(modelManagerProvider))),
          ),
          const Divider(height: 1),
          ListTile(
            leading: Icon(Icons.tune, color: scheme.onSurfaceVariant),
            title: const Text('模型管理'),
            subtitle: const Text('下载与管理 AI 模型'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push(RoutePaths.modelSetup),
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

  /// 模型信息 subtitle（UI-04）：行1 = `ModelInfo.metaLine`（名称·大小·量化），
  /// 行2 = 后端·状态。未加载返回「未加载模型」；scope 外 id（自定义导入/不同映射）
  /// 回退显示原始 id + 后端·状态，避免误显「未加载模型」（评审回填 MEDIUM-4）。
  String _modelInfoText(ModelManager mgr) {
    final id = mgr.loadedModelId;
    if (id == null) return '未加载模型';
    final info = kModelScopeModels.where((m) => m.id == id).firstOrNull;
    if (info == null) {
      final backend = mgr.loadedBackend ?? '—';
      final statusLabel = switch (mgr.status.value) {
        ModelLoadStatusReady() => '已就绪',
        ModelLoadStatusLoading() => '加载中',
        ModelLoadStatusError() => '加载失败',
      };
      return '$id\n$backend · $statusLabel';
    }
    final line1 = info.metaLine;
    final backend = mgr.loadedBackend ?? '—';
    final statusLabel = switch (mgr.status.value) {
      ModelLoadStatusReady() => '已就绪',
      ModelLoadStatusLoading() => '加载中',
      ModelLoadStatusError() => '加载失败',
    };
    return '$line1\n$backend · $statusLabel';
  }

  /// AI 开关切换：首次开启（prefs 尚无记录）强弹 [FirstAuthDialog]（复用，不重建）；
  /// 弹窗返回 `true` 后由本函数显式 [ModelProvider.enableAi]，不依赖弹窗内部
  /// 副作用；返回 `false`（暂不使用/取消）开关保持关闭。非首次直接 enable/disable。
  Future<void> _onAiToggle(
      BuildContext context, WidgetRef ref, bool enabled) async {
    final prefs = ref.read(sharedPreferencesProvider);
    if (enabled && prefs.getBool('ai_enabled_pref') == null) {
      if (!context.mounted) return;
      final agreed = await showDialog<bool>(
        context: context,
        builder: (_) => const FirstAuthDialog(),
      );
      // 与原弹窗内副作用等价：同意→enableAi；暂不使用→disableAi（记录拒绝）；
      // 取消（null）不写，下次开启仍弹窗。副作用均由本函数显式执行。
      if (agreed == true) {
        await ref.read(modelProviderProvider.notifier).enableAi();
      } else if (agreed == false) {
        await ref.read(modelProviderProvider.notifier).disableAi();
      }
      return;
    }
    final notifier = ref.read(modelProviderProvider.notifier);
    if (enabled) {
      await notifier.enableAi();
    } else {
      await notifier.disableAi();
    }
  }

}
