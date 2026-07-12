import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/route_paths.dart';
import '../../../core/services/llm/llm_providers.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/notice_box.dart';
import '../../../core/utils/providers.dart';
import '../../../features/ai/providers/model_setup_notifier.dart';
import '../../../features/ai/ui/model_setup_page.dart' as ai_page;
import '../data/models/model_info.dart';
import '../data/repositories/model_scanner.dart';
import 'dialogs/download_confirm_dialogs.dart';
import 'dialogs/first_auth_dialog.dart';
import '../providers/model_download_notifier.dart';
import '../providers/model_provider.dart';
import 'widgets/detected_model_card.dart';
import 'widgets/manual_mode_guide.dart';
import 'widgets/model_download_card.dart';

/// 模型设置页（Phase 8，扩展 Phase 7 `ModelSetupSupported` 态）。
///
/// 非支持态（Unsupported/Unavailable/Checking）复用 Phase 7 渲染（[ai_page.ModelSetupPage]），
/// 仅 `ModelSetupSupported` 展开完整三区 UI。纯 `ref.watch`：所有副作用经 Notifier
/// 派发；iOS 进后台自动暂停下载，返回前台自动恢复。
class ModelSetupPage extends ConsumerStatefulWidget {
  const ModelSetupPage({super.key});

  @override
  ConsumerState<ModelSetupPage> createState() => _ModelSetupPageState();
}

class _ModelSetupPageState extends ConsumerState<ModelSetupPage>
    with WidgetsBindingObserver {
  static const String _aiEnabledKey = 'ai_enabled_pref';
  // embedding 模型（minilm_embed）随包内置，无下载流程，不纳入下载生命周期。
  static const List<String> _modelIds = <String>['minicpm5', 'qwen3'];

  bool _firstAuthShown = false;
  String? _recommendedId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initRecommended();
  }

  Future<void> _initRecommended() async {
    final id = await ref.read(modelProviderProvider.notifier).getDefaultModelId();
    if (mounted) setState(() => _recommendedId = id);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _pauseActiveDownloads();
    } else if (state == AppLifecycleState.resumed) {
      _resumePausedDownloads();
    }
  }

  /// iOS 进后台：暂停所有活跃下载并提示（MODEL-04）。
  void _pauseActiveDownloads() {
    var paused = false;
    for (final id in _modelIds) {
      final s = ref.read(modelDownloadNotifierProvider(id));
      if (s is DownloadStatusDownloading) {
        ref.read(modelDownloadNotifierProvider(id).notifier).pause();
        paused = true;
      }
    }
    if (paused && mounted) {
      unawaited(
        showDialog(context: context, builder: (_) => const BackgroundPauseDialog()),
      );
    }
  }

  /// 返回前台：自动恢复被后台暂停的下载。
  void _resumePausedDownloads() {
    for (final id in _modelIds) {
      final s = ref.read(modelDownloadNotifierProvider(id));
      if (s is DownloadStatusPaused) {
        unawaited(ref.read(modelDownloadNotifierProvider(id).notifier).resume());
      }
    }
  }

  void _onDownloadStateChange(_, DownloadStatus next) {
    if (next is DownloadStatusError && next.neededGb != null && mounted) {
      unawaited(
        showDialog(
          context: context,
          builder: (_) => DiskSpaceDialog(
            neededGb: (next.neededGb ?? 0).toStringAsFixed(1),
            availableGb: (next.availableGb ?? 0).toStringAsFixed(1),
          ),
        ),
      );
    }
  }

  /// 首次进入 Supported 态（ai_enabled_pref 未设定）弹一次授权 Dialog。
  void _maybeShowFirstAuth(ModelSetupState setupState) {
    if (setupState is! ModelSetupSupported) return;
    if (_firstAuthShown) return;
    final prefs = ref.read(sharedPreferencesProvider);
    if (prefs.getBool(_aiEnabledKey) != null) return;
    _firstAuthShown = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final agreed = await showDialog<bool>(
        context: context,
        builder: (_) => const FirstAuthDialog(),
      );
      if (!mounted) return;
      final notifier = ref.read(modelProviderProvider.notifier);
      // 与原弹窗内副作用等价：同意→enableAi；暂不使用→disableAi（记录拒绝，
      // 避免重复弹窗）；取消（null）不写。副作用由调用方显式执行。
      if (agreed == true) {
        await notifier.enableAi();
      } else if (agreed == false) {
        await notifier.disableAi();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final setupState = ref.watch(modelSetupNotifierProvider);

    // 监听下载错误：磁盘空间不足弹 Dialog（MODEL-01）。
    ref.listen(modelDownloadNotifierProvider('minicpm5'), _onDownloadStateChange);
    ref.listen(modelDownloadNotifierProvider('qwen3'), _onDownloadStateChange);

    _maybeShowFirstAuth(setupState);

    return switch (setupState) {
      ModelSetupSupported() =>
        _SupportedScaffold(recommendedId: _recommendedId),
      _ => const ai_page.ModelSetupPage(),
    };
  }
}

/// `ModelSetupSupported` 态完整三区布局 + iOS 前台提示条。
class _SupportedScaffold extends ConsumerWidget {
  const _SupportedScaffold({this.recommendedId});

  final String? recommendedId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final mini = ref.watch(modelDownloadNotifierProvider('minicpm5'));
    final qwen = ref.watch(modelDownloadNotifierProvider('qwen3'));
    final showHint = Platform.isIOS &&
        (mini is DownloadStatusDownloading ||
            mini is DownloadStatusPaused ||
            qwen is DownloadStatusDownloading ||
            qwen is DownloadStatusPaused);
    final scan = ref.watch(modelScanNotifierProvider);
    // 反向引导（断层 A）：任一聊天模型已下载完成后，提示返回聊天页即可使用 AI，
    // 打通「下载完成 → 回聊天」闭环。
    final chatModelReady =
        mini is DownloadStatusDownloaded || qwen is DownloadStatusDownloaded;

    return Scaffold(
      // 与降级态（ai_page.ModelSetupPage）对齐：显式提供返回键，保证所有状态
      // 下「返回」都可见，避免 Supported 态仅靠自动推断、根路由下缺失返回入口。
      appBar: AppBar(
        // 与降级态对齐：显式提供返回键。优先 pop，根路由（无上一页）下改跳首页，
        // 避免返回键可见却点了无反应。
        leading: BackButton(
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go(RoutePaths.conversations);
            }
          },
        ),
        title: const Text('模型设置'),
        elevation: 0,
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (showHint)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.sm,
                ),
                color: scheme.surfaceContainer,
                child: Text(
                  '请保持 App 前台，下载将在进入后台时自动暂停。',
                  style: textTheme.bodySmall
                      ?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
            if (chatModelReady)
              const NoticeBox(
                type: NoticeType.success,
                variant: NoticeVariant.banner,
                icon: Icons.check_circle_outline,
                message: '模型已就绪，返回聊天页即可使用 AI 建议',
              ),
            Expanded(
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: AppSpacing.pageHorizontal,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const _SectionHeading('下载模型'),
                    AppSpacing.gapMd,
                    ModelDownloadCard(
                      modelId: 'minicpm5',
                      isRecommended: recommendedId == 'minicpm5',
                    ),
                    AppSpacing.gapMd,
                    ModelDownloadCard(
                      modelId: 'qwen3',
                      isRecommended: recommendedId == 'qwen3',
                    ),
                    AppSpacing.gapMd,
                    _BundledEmbeddingCard(
                      modelId: 'minilm_embed',
                      isRecommended: recommendedId == 'minilm_embed',
                    ),
                    AppSpacing.gapXxl,
                    const _SectionHeading('手动导入'),
                    AppSpacing.gapMd,
                    const ManualModeGuide(),
                    AppSpacing.gapXxl,
                    const _SectionHeading('已检测到的模型'),
                    AppSpacing.gapMd,
                    _DetectedSection(scan: scan),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 内置模型卡片（embedding 模型随包分发，免下载）。
///
/// 仅展示「已内置 · 免下载」状态与首次使用自动安装的说明，无下载/暂停/重试
/// 动作（区别于 [ModelDownloadCard]）。
class _BundledEmbeddingCard extends StatelessWidget {
  const _BundledEmbeddingCard({
    required this.modelId,
    this.isRecommended = false,
  });

  final String modelId;
  final bool isRecommended;

  @override
  Widget build(BuildContext context) {
    final model = modelInfoById(modelId);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Card(
      margin: AppSpacing.cardMargin,
      color: scheme.surfaceContainer,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.inventory_2, color: scheme.onSurfaceVariant),
                AppSpacing.gapSm,
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(model.name, style: textTheme.titleMedium),
                      const SizedBox(height: AppSpacing.xs),
                      Wrap(
                        spacing: AppSpacing.xs,
                        runSpacing: AppSpacing.xs,
                        children: [
                          if (isRecommended)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.xs,
                                vertical: AppSpacing.xs / 2,
                              ),
                              decoration: BoxDecoration(
                                color: scheme.secondaryContainer,
                                borderRadius: BorderRadius.circular(AppSpacing.radiusXs),
                              ),
                              child: Text(
                                '推荐设备使用',
                                style: textTheme.bodySmall
                                    ?.copyWith(color: scheme.onSecondaryContainer),
                              ),
                            ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.xs,
                              vertical: AppSpacing.xs / 2,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(AppSpacing.radiusXs),
                            ),
                            child: Text(
                              '已内置 · 免下载',
                              style: textTheme.bodySmall
                                  ?.copyWith(color: scheme.onSurfaceVariant),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            AppSpacing.gapMd,
            Text(model.metaLine, style: textTheme.bodyMedium),
            AppSpacing.gapMd,
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(AppSpacing.md),
              decoration: BoxDecoration(
                color: scheme.secondaryContainer,
                borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
              ),
              child: Text(
                '已随安装包内置，无需下载；首次使用端侧语义检索时自动安装'
                '（约 ${model.sizeLabel}）。',
                style: textTheme.bodyMedium
                    ?.copyWith(color: scheme.onSecondaryContainer),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 区标题（titleLarge）。
class _SectionHeading extends StatelessWidget {
  const _SectionHeading(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Text(
        text,
        style: Theme.of(context).textTheme.titleLarge,
      );
}

/// 区3：已检测模型列表或空态。
class _DetectedSection extends StatelessWidget {
  const _DetectedSection({required this.scan});

  final ModelScanState scan;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final scan = this.scan;
    if (scan is! ModelScanDone || scan.models.isEmpty) {
      return Text(
        '尚未检测到模型。下载或从「手动导入」放置 GGUF 文件后将显示在此。',
        style: textTheme.bodyMedium,
      );
    }
    return Column(
      children: [
        for (final model in scan.models) ...[
          DetectedModelCard(model: model),
          AppSpacing.gapMd,
        ],
      ],
    );
  }
}
