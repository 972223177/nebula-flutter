import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:nebula_flutter/core/constants/route_paths.dart';
import 'package:nebula_flutter/core/services/llm/llm_providers.dart';
import 'package:nebula_flutter/core/services/llm/model_manager.dart';
import 'package:nebula_flutter/core/theme/app_theme.dart';
import 'package:nebula_flutter/core/theme/app_palette.dart';
import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/section_bg.dart';
import 'package:nebula_flutter/core/theme/theme_profile.dart';
import 'package:nebula_flutter/core/utils/providers.dart';
import 'package:nebula_flutter/core/widgets/nebula_list_tile.dart';
import 'package:nebula_flutter/core/widgets/nebula_scaffold.dart';
import 'package:nebula_flutter/core/widgets/nebula_sheet.dart';
import 'package:nebula_flutter/core/services/llm/model_setup_notifier.dart';
import 'package:nebula_flutter/features/model_management/data/models/model_info.dart';
import 'package:nebula_flutter/features/model_management/providers/model_provider.dart';
import 'package:nebula_flutter/features/model_management/ui/dialogs/first_auth_dialog.dart';
import 'package:nebula_flutter/features/ai/providers/ai_context_pref_provider.dart';
import 'package:nebula_flutter/generated/nebula/user/user.pbenum.dart';
import 'package:nebula_flutter/features/settings/providers/privacy_notifier.dart';
import 'package:nebula_flutter/features/settings/ui/server_clock_debug_section.dart';

/// 设置页（主题切换 + 好友申请模式 + 调试面板）。
///
/// 各分组（外观/隐私/AI/调试）已抽取为相互独立的 Widget，各自只 [ref.watch]
/// 自身依赖的 Provider，因此仅当对应状态变化时才会触发该分组的 build，
/// 避免全局或无关状态刷新影响其他分组（详见各 `*Section` 组件）。
///
/// 软分组（plan 极光主题 C）：每个 section 内部所有 ListTile 共享
/// [groupColor] + 圆角归属形成 M3 软分组容器，**section 之间**用
/// [AppSpacing.sm] 隔开，**section 内部** 不再画硬分割线
/// （[NebulaDivider] 全部移除）。
class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  @override
  void initState() {
    super.initState();
    // 进入页面一次性拉取隐私配置：放 initState（仅执行一次），
    // 避免写在 build() 内被 ref.watch 变化反复触发 addPostFrameCallback 重复加载。
    ref.read(privacyNotifierProvider.notifier).load();
  }

  @override
  Widget build(BuildContext context) {
    // 本页只负责组装各独立分组，自身不 watch 任何 Provider，
    // 因此不会因任何分组状态变化而整体重建。
    return NebulaScaffold(
      appBar: AppBar(title: const Text('设置')),
      body: ListView(
        // 软分组（plan 极光主题 C）：ListView padding 控制整页上下间距，
        // section 之间用 [AppSpacing.gapLg] 隔开（更显著的视觉区隔），让
        // 每个 section 自带的 groupColor 形成 M3 软分组容器。
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
        children: const [
          _AppearanceSection(),
          AppSpacing.gapLg,
          _PrivacySection(),
          AppSpacing.gapLg,
          _AiSection(),
          AppSpacing.gapLg,
          _DebugSection(),
        ],
      ),
    );
  }
}

/// 设置项分组标题（P2-2）：小标题样式，走主题 `colorScheme.primary`，间距走令牌。
Widget _sectionTitle(BuildContext context, String title) {
  final scheme = Theme.of(context).colorScheme;
  return Padding(
    padding: const EdgeInsets.only(
      left: AppSpacing.lg,
      right: AppSpacing.lg,
      top: AppSpacing.lg,
      bottom: AppSpacing.sm,
    ),
    child: Text(
      title,
      style: Theme.of(context).textTheme.titleSmall?.copyWith(
        color: scheme.primary,
        fontWeight: FontWeight.w600,
      ),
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

/// 外观分组：依赖 [themeProvider]（明暗）与 [paletteProvider]（花色板）。
///
/// 软分组（plan 极光主题 C）：section 内 2 个 ListTile 组成一段分组——首项
/// `isFirstInGroup` 圆上角、末项 `isLastInGroup` 圆下角，共享 [sectionBg]
/// 形成分组容器。
class _AppearanceSection extends ConsumerWidget {
  const _AppearanceSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeProvider);
    final palette = ref.watch(paletteProvider);
    final scheme = Theme.of(context).colorScheme;
    final bg = sectionBg(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionTitle(context, '外观'),
        Container(
          margin: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          child: NebulaListTile(
            backgroundColor: bg,
            isFirstInGroup: true,
            isLastInGroup: false,
            leading: Container(
              // 主题模式是本分支暗色极光的落点：图标外裹品牌主色微光。
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                boxShadow: context.elevationTokens.glow(
                  scheme.primary,
                  opacity: 0.3,
                  blur: 12,
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.xs),
                child: Icon(Icons.dark_mode, color: scheme.onSurfaceVariant),
              ),
            ),
            title: const Text('主题模式'),
            subtitle: Text(_themeLabel(themeMode)),
            onTap: () => _showThemePicker(context, ref, themeMode),
          ),
        ),
        Container(
          margin: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          child: NebulaListTile(
            backgroundColor: bg,
            isFirstInGroup: false,
            isLastInGroup: true,
            leading: Icon(
              Icons.palette_outlined,
              color: scheme.onSurfaceVariant,
            ),
            title: const Text('主题色'),
            subtitle: Text(palette.label),
            onTap: () => _showPalettePicker(context, ref, palette),
          ),
        ),
      ],
    );
  }

  Future<void> _showThemePicker(
    BuildContext context,
    WidgetRef ref,
    ThemeMode current,
  ) async {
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

  /// 主题色选择：4 套 [AppPalette]（默认「极光」+ 石墨 / 墨蓝 / 苔绿）。
  ///
  /// 选中后立即生效（[paletteProvider] 驱动主题重建）并写入 SharedPreferences。
  Future<void> _showPalettePicker(
    BuildContext context,
    WidgetRef ref,
    AppPalette current,
  ) async {
    final selected = await NebulaSheet.singleSelect<AppPalette>(
      context,
      title: '选择主题色',
      initial: current,
      values: [
        for (final palette in AppPalette.values) (palette.label, palette),
      ],
    );
    if (selected != null) {
      ref.read(paletteProvider.notifier).setPalette(selected);
    }
  }
}

/// 隐私分组：仅依赖 [privacyNotifierProvider]。好友申请模式变化时只有本分组重建。
///
/// 软分组（plan 极光主题 C）：section 内只有 1 个 ListTile，独立项四周圆角。
class _PrivacySection extends ConsumerWidget {
  const _PrivacySection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final approvalMode = ref.watch(privacyNotifierProvider);
    final bg = sectionBg(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionTitle(context, '隐私'),
        Container(
          margin: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          child: NebulaListTile(
            backgroundColor: bg,
            isFirstInGroup: true,
            isLastInGroup: true,
            leading: const Icon(Icons.person_add_alt),
            title: const Text('好友申请模式'),
            subtitle: Text(_approvalLabel(approvalMode)),
            onTap: () => _showApprovalPicker(context, ref, approvalMode),
          ),
        ),
      ],
    );
  }

  Future<void> _showApprovalPicker(
    BuildContext context,
    WidgetRef ref,
    FriendApprovalMode current,
  ) async {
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

/// 模型信息 subtitle（UI-04）：行1 = `ModelInfo.metaLine`（名称·大小·量化），
/// 行2 = 后端·状态。scope 外 id（自定义导入/不同映射）回退显示原始 id + 后端·状态，
/// 避免误显「未加载模型」（评审回填 MEDIUM-4）。
///
/// **未加载时的诚实回退**：`ModelManager` 的加载是聊天页首次推理时的懒加载，
/// 设置页未点过推理时 `loadedModelId` 恒为 null。此时若已有下载好的 chat 模型，
/// 应展示「已下载 · 待加载」而非笼统「未加载模型」，与聊天页「已就绪可用」一致。
String _modelInfoText(ModelManager mgr, ModelProviderState aiState) {
  final id = mgr.loadedModelId;
  final statusLabel = _modelStatusLabel(mgr.status.value);
  if (id != null) {
    final info = kModelScopeModels.where((m) => m.id == id).firstOrNull;
    final backend = mgr.loadedBackend?.name ?? '—';
    final line1 = info?.metaLine ?? id;
    return '$line1\n$backend · $statusLabel';
  }
  // 未加载：回退到已下载的默认（或首个）chat 模型信息。
  final downloadedChat = aiState is ModelProviderReady
      ? kModelScopeModels.where(
          (m) => !m.isEmbedding && aiState.downloadedIds.contains(m.id),
        )
      : const Iterable<ModelInfo>.empty();
  if (downloadedChat.isEmpty) return '未加载模型';
  final defaultId = aiState is ModelProviderReady
      ? aiState.defaultModelId
      : null;
  final info = downloadedChat.firstWhere(
    (m) => m.id == defaultId,
    orElse: () => downloadedChat.first,
  );
  return '${info.metaLine}\n已下载 · 待加载';
}

/// 模型加载状态文案（两条分支共用，避免重复 switch）。
String _modelStatusLabel(ModelLoadStatus status) => switch (status) {
  ModelLoadStatusReady() => '已就绪',
  ModelLoadStatusLoading() => '加载中',
  ModelLoadStatusError() => '加载失败',
};

/// AI 分组：依赖 [modelProviderProvider] / [modelSetupNotifierProvider] /
/// [aiContextPrefProvider] / [modelManagerProvider]。仅当以上任一状态变化时本分组重建。
class _AiSection extends ConsumerWidget {
  const _AiSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final aiState = ref.watch(modelProviderProvider);
    final aiEnabled = aiState is ModelProviderReady ? aiState.aiEnabled : false;
    // 设备能力以 [modelSetupNotifierProvider] 为唯一真实检测源（SSOT）——它构造即
    // 异步跑 PlatformCapabilityDetector.detect()。此前误用 llm_providers 的占位
    // Provider（恒返回 Unknown），导致设置页永远判定「不支持」。
    final setupState = ref.watch(modelSetupNotifierProvider);
    final aiSupported = setupState is ModelSetupSupported;
    final aiChecking =
        setupState is ModelSetupInitial || setupState is ModelSetupChecking;
    final disableCtx = ref.watch(aiContextPrefProvider);

    final scheme = Theme.of(context).colorScheme;
    final bg = sectionBg(context);
    // 三态文案：检测中不误报「不支持」，避免检测尚未落定时的错误灰化提示。
    final aiSubtitle = aiSupported
        ? '在设备本地运行，不上传消息'
        : (aiChecking ? '正在检测设备能力…' : '当前设备不支持 AI 推理');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionTitle(context, 'AI'),
        Container(
          margin: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          child: NebulaListTile(
            backgroundColor: bg,
            isFirstInGroup: true,
            isLastInGroup: false,
            leading: Container(
              // AI 智能回复：auto_awesome 图标外裹品牌主色微光，呼应聊天 AI 按钮。
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                boxShadow: context.elevationTokens.glow(
                  scheme.primary,
                  opacity: 0.3,
                  blur: 12,
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.xs),
                child: Icon(Icons.auto_awesome, color: scheme.onSurfaceVariant),
              ),
            ),
            title: const Text('AI 智能回复'),
            subtitle: Text(aiSubtitle),
            trailing: Switch(
              key: const Key('aiEnabledSwitch'),
              value: aiEnabled,
              activeThumbColor: scheme.primary,
              onChanged: aiSupported ? (v) => _onAiToggle(context, ref, v) : null,
            ),
          ),
        ),
        Container(
          margin: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          child: NebulaListTile(
            backgroundColor: bg,
            isFirstInGroup: false,
            isLastInGroup: false,
            leading: Icon(Icons.chat_bubble_outline, color: scheme.onSurfaceVariant),
            title: const Text('禁用聊天记录上下文'),
            subtitle: const Text('开启后「建议」不可用，润色也不读取聊天记录'),
            onTap: aiEnabled
                ? () => _onContextToggle(context, ref, !disableCtx)
                : null,
            trailing: Switch(
              value: disableCtx,
              activeThumbColor: scheme.primary,
              onChanged: aiEnabled
                  ? (v) => _onContextToggle(context, ref, v)
                  : null,
            ),
          ),
        ),
        Container(
          margin: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          child: NebulaListTile(
            backgroundColor: bg,
            isFirstInGroup: false,
            isLastInGroup: false,
            leading: Icon(Icons.memory, color: scheme.onSurfaceVariant),
            title: const Text('模型信息'),
            subtitle: Text(_modelInfoText(ref.watch(modelManagerProvider), aiState)),
          ),
        ),
        Container(
          margin: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          child: NebulaListTile(
            backgroundColor: bg,
            isFirstInGroup: false,
            isLastInGroup: false,
            leading: Icon(Icons.tune, color: scheme.onSurfaceVariant),
            title: const Text('模型管理'),
            subtitle: const Text('下载与管理 AI 模型'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push(RoutePaths.modelSetup),
          ),
        ),
        Container(
          margin: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          child: NebulaListTile(
            backgroundColor: bg,
            isFirstInGroup: false,
            isLastInGroup: false,
            leading:
                Icon(Icons.verified_user, color: scheme.onSurfaceVariant),
            title: const Text('AI Skill 信任管理'),
            subtitle: const Text('管理各 AI 能力的调用授权'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push(RoutePaths.aiSkills),
          ),
        ),
        Container(
          margin: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          child: NebulaListTile(
            backgroundColor: bg,
            isFirstInGroup: false,
            isLastInGroup: true,
            leading: Icon(Icons.cloud_outlined, color: scheme.onSurfaceVariant),
            title: const Text('云端 AI 提供商'),
            subtitle: const Text('配置云端模型提供商与默认策略'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push(RoutePaths.aiProviders),
          ),
        ),
      ],
    );
  }

  /// AI 开关切换：首次开启（prefs 尚无记录）强弹 [FirstAuthDialog]（复用，不重建）；
  /// 弹窗返回 `true` 后由本函数显式 [ModelProvider.enableAi]，不依赖弹窗内部
  /// 副作用；返回 `false`（暂不使用/取消）开关保持关闭。非首次直接 enable/disable。
  /// 每次实际变更后给出 SnackBar 反馈（P2-2）。
  Future<void> _onAiToggle(
    BuildContext context,
    WidgetRef ref,
    bool enabled,
  ) async {
    final prefs = ref.read(sharedPreferencesProvider);
    if (enabled && prefs.getBool('ai_enabled_pref') == null) {
      if (!context.mounted) return;
      final agreed = await showFirstAuthDialog(context);
      // 与原弹窗内副作用等价：同意→enableAi；暂不使用→disableAi（记录拒绝）；
      // 取消（null）不写，下次开启仍弹窗。副作用均由本函数显式执行。
      if (agreed == true) {
        await ref.read(modelProviderProvider.notifier).enableAi();
        if (context.mounted) _showAiSnack(context, true);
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
    if (context.mounted) _showAiSnack(context, enabled);
  }

  void _showAiSnack(BuildContext context, bool enabled) {
    final messenger = ScaffoldMessenger.of(context);
    // 连续切换时立即替换当前 SnackBar，而非排队等待（提升连续操作反馈体验）。
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(content: Text(enabled ? '已开启 AI 智能回复' : '已关闭 AI 智能回复')),
    );
  }

  /// 禁用聊天记录上下文开关：写 pref 后给出 SnackBar 反馈（P2-2）。
  Future<void> _onContextToggle(
    BuildContext context,
    WidgetRef ref,
    bool disabled,
  ) async {
    await ref.read(aiContextPrefProvider.notifier).setDisabled(disabled);
    if (context.mounted) {
      final messenger = ScaffoldMessenger.of(context);
      // 连续切换时立即替换当前 SnackBar，而非排队等待。
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(content: Text(disabled ? '已禁用聊天记录上下文' : '已启用聊天记录上下文')),
      );
    }
  }
}

/// 调试分组：仅 debug 模式可见。[ServerClockDebugSection] 自身已对 [kDebugMode]
/// 守卫，且其内部实时刷新走独立的 [StreamBuilder]，不会触发本分组整体重建。
class _DebugSection extends StatelessWidget {
  const _DebugSection();

  @override
  Widget build(BuildContext context) {
    // 仅 debug 模式显示（与 ServerClockDebugSection 内部守卫一致，避免空标题）。
    if (!kDebugMode) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [_sectionTitle(context, '调试'), const ServerClockDebugSection()],
    );
  }
}
