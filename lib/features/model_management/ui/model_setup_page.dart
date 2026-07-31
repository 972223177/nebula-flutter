import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:llamadart/llamadart.dart';

import 'package:nebula_flutter/core/constants/route_paths.dart';
import 'package:nebula_flutter/core/services/llm/llm_providers.dart';
import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';
import 'package:nebula_flutter/core/widgets/nebula_scaffold.dart';
import 'package:nebula_flutter/core/widgets/notice_box.dart';
import 'package:nebula_flutter/core/utils/providers.dart';
import 'package:nebula_flutter/features/ai/providers/model_setup_notifier.dart';
import 'package:nebula_flutter/features/model_management/data/models/model_info.dart';
import 'package:nebula_flutter/features/model_management/data/repositories/model_scanner.dart';
import 'package:nebula_flutter/features/model_management/ui/dialogs/download_confirm_dialogs.dart';
import 'package:nebula_flutter/features/model_management/ui/dialogs/first_auth_dialog.dart';
import 'package:nebula_flutter/features/model_management/providers/model_download_notifier.dart';
import 'package:nebula_flutter/features/model_management/providers/model_provider.dart';
import 'package:nebula_flutter/features/model_management/ui/widgets/detected_model_card.dart';
import 'package:nebula_flutter/features/model_management/ui/widgets/manual_mode_guide.dart';
import 'package:nebula_flutter/features/model_management/ui/widgets/model_download_card.dart';

/// 模型设置页（Phase 7 降级态 + Phase 8 Supported 三区 UI 合并为单一页面）。
///
/// 依据 [modelSetupNotifierProvider] 分流：
/// - `ModelSetupSupported` → [_SupportedBody] 完整三区 UI（下载/导入/检测）
///   + iOS 前后台下载生命周期；
/// - 其余态（Initial/Checking/Unsupported/Unavailable）→ [_DegradeBody] 诚实降级说明。
/// AppBar 与返回键由本页统一提供（根路由下兜底跳首页）；首次授权弹窗、推荐模型
/// 等副作用经 Notifier 派发。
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
    // 进入即扫描模型目录，自动识别用户手动放入的 GGUF（无需先点「刷新扫描」）。
    // 必须延迟到首帧构建完成后执行：scan() 首行即同步写入 provider 状态
    // （ModelScanScanning），在 initState/build 阶段直接写 provider 会触发
    // Riverpod「Tried to modify a provider while the widget tree was building」。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // 仅当扫描态为空闲时才自动扫描：避免覆盖已预置的扫描结果（如测试预填的
      // ModelScanDone），也避免对已扫描完成的页面重复触发。
      if (ref.read(modelScanNotifierProvider) is ModelScanIdle) {
        unawaited(ref.read(modelScanNotifierProvider.notifier).scan());
      }
    });
  }

  Future<void> _initRecommended() async {
    final id = await ref
        .read(modelProviderProvider.notifier)
        .getDefaultModelId();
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
      // 回到前台再扫描一次，捕获用户在 App 外放入的模型文件。
      unawaited(ref.read(modelScanNotifierProvider.notifier).scan());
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
      unawaited(showBackgroundPauseDialog(context));
    }
  }

  /// 返回前台：自动恢复被后台暂停的下载。
  void _resumePausedDownloads() {
    for (final id in _modelIds) {
      final s = ref.read(modelDownloadNotifierProvider(id));
      if (s is DownloadStatusPaused) {
        unawaited(
          ref.read(modelDownloadNotifierProvider(id).notifier).resume(),
        );
      }
    }
  }

  void _onDownloadStateChange(_, DownloadStatus next) {
    if (next is DownloadStatusError && next.neededGb != null && mounted) {
      unawaited(
        showDiskSpaceDialog(
          context,
          neededGb: (next.neededGb ?? 0).toStringAsFixed(1),
          availableGb: (next.availableGb ?? 0).toStringAsFixed(1),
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
      final agreed = await showFirstAuthDialog(context);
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
    ref.listen(
      modelDownloadNotifierProvider('minicpm5'),
      _onDownloadStateChange,
    );
    ref.listen(modelDownloadNotifierProvider('qwen3'), _onDownloadStateChange);

    _maybeShowFirstAuth(setupState);

    // 统一返回逻辑：可 pop 则回上一页，根路由（无上一页）兜底跳首页。
    void onBack() {
      if (context.canPop()) {
        context.pop();
      } else {
        context.go(RoutePaths.conversations);
      }
    }

    return NebulaScaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: onBack),
        title: const Text('模型设置'),
        elevation: 0,
      ),
      body: switch (setupState) {
        ModelSetupSupported(:final gpuType) => _SupportedBody(
          recommendedId: _recommendedId,
          gpuType: gpuType,
        ),
        _ => const _DegradeBody(),
      },
    );
  }
}

/// `ModelSetupSupported` 态完整三区布局 + iOS 前台提示条（含「返回聊天」引导横幅）。
///
/// 仅渲染 body；AppBar 与返回键由 [ModelSetupPage] 统一提供。
class _SupportedBody extends ConsumerWidget {
  const _SupportedBody({this.recommendedId, required this.gpuType});

  final String? recommendedId;
  final GpuBackend gpuType;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final auroraColors = theme.extension<AuroraColors>();
    final isDark = theme.brightness == Brightness.dark;

    final mini = ref.watch(modelDownloadNotifierProvider('minicpm5'));
    final qwen = ref.watch(modelDownloadNotifierProvider('qwen3'));
    final showHint =
        Platform.isIOS &&
        (mini is DownloadStatusDownloading ||
            mini is DownloadStatusPaused ||
            qwen is DownloadStatusDownloading ||
            qwen is DownloadStatusPaused);
    final scan = ref.watch(modelScanNotifierProvider);
    // 反向引导（断层 A）：任一聊天模型已下载完成后，提示返回聊天页即可使用 AI，
    // 打通「下载完成 → 回聊天」闭环。
    final chatModelReady =
        mini is DownloadStatusDownloaded || qwen is DownloadStatusDownloaded;

    // 运行模式提示：优先用模型已加载后的引擎真实后端（loadedBackend），
    // 未加载时回退到能力探测的预测值 gpuType。CPU 降级模式告知用户性能较慢；
    // 明确 GPU 后端提示已启用；auto/blas 等不确定后端归为中性「已就绪」，
    // 避免把引擎自动选择误报为 GPU（根因修复：加载前只能预测）。
    final effectiveGpuType =
        ref.watch(modelManagerProvider).loadedBackend ?? gpuType;
    final backendNotice = switch (effectiveGpuType) {
      GpuBackend.cpu => const NoticeBox(
        type: NoticeType.warning,
        variant: NoticeVariant.block,
        icon: Icons.memory,
        message: '当前以 CPU 模式运行，端侧推理速度较慢，但可正常使用。',
      ),
      GpuBackend.metal ||
      GpuBackend.vulkan ||
      GpuBackend.cuda ||
      GpuBackend.opencl ||
      GpuBackend.hip => const NoticeBox(
        type: NoticeType.success,
        variant: NoticeVariant.block,
        icon: Icons.flash_on,
        message: 'GPU 加速已启用，端侧推理性能更佳。',
      ),
      _ => const NoticeBox(
        type: NoticeType.info,
        variant: NoticeVariant.block,
        icon: Icons.auto_awesome,
        message: '端侧推理已就绪，引擎将自动选择最优后端（GPU 或 CPU）。',
      ),
    };

    return SafeArea(
      child: Column(
        children: [
          if (showHint)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.sm,
              ),
              // 横幅容器全栈级派生：暗色下走 onDeep@0.08（与 CardTheme 全局
              // Card 容器派生同源 — 都是「浮起于 page 背景」的容器），
              // light 保持 M3 stock surfaceContainer。
              color: isDark && auroraColors != null
                  ? auroraColors.onDeep.withValues(alpha: 0.08)
                  : scheme.surfaceContainer,
              child: Text(
                '请保持 App 前台，下载将在进入后台时自动暂停。',
                style: textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          if (chatModelReady)
            Container(
              // 横幅与下方主体内容之间的合理间距，避免紧贴。
              margin: const EdgeInsets.only(bottom: AppSpacing.md),
              child: const NoticeBox(
                type: NoticeType.success,
                variant: NoticeVariant.banner,
                icon: Icons.check_circle_outline,
                message: '模型已就绪，返回聊天页即可使用 AI 建议',
              ),
            ),
          Expanded(
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: AppSpacing.pageHorizontal,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  backendNotice,
                  AppSpacing.gapMd,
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
    );
  }
}

/// 非支持态（Initial/Checking/Unsupported/Unavailable）诚实降级说明体。
///
/// 与 [_SupportedBody] 共享 [ModelSetupPage] 的 AppBar/返回键；本 widget 仅渲染内容。
class _DegradeBody extends ConsumerWidget {
  const _DegradeBody();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(modelSetupNotifierProvider);
    final notifier = ref.read(modelSetupNotifierProvider.notifier);

    return switch (state) {
      ModelSetupInitial() || ModelSetupChecking() => const SafeArea(
        child: Center(child: CircularProgressIndicator()),
      ),
      ModelSetupUnsupported(:final reason) => _UnsupportedView(reason: reason),
      // 降级体仅在非 Supported 态被渲染，此处为不可达兜底。
      ModelSetupSupported() => const SizedBox.shrink(),
      ModelSetupUnavailable(:final errorDetail) => _UnavailableView(
        errorDetail: errorDetail,
        onRetry: notifier.retry,
      ),
    };
  }
}

/// 设备不支持分支（UI-SPEC Page 1）。
class _UnsupportedView extends StatelessWidget {
  final String reason;

  const _UnsupportedView({required this.reason});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final scheme = theme.colorScheme;
    final auroraColors = theme.extension<AuroraColors>();
    final isDark = theme.brightness == Brightness.dark;

    return SafeArea(
      child: Center(
        child: SingleChildScrollView(
          child: Padding(
            padding: AppSpacing.pageHorizontal,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // 64px 加载过渡类大图标全栈级派生：暗色下走 auroraColors.aurora
                // （与 LoadingBarrier / OperationSpinner / RefreshButton 加载过渡
                // 模式一致），light 保持 M3 规范 primary。
                Icon(
                  Icons.device_unknown,
                  size: 64,
                  color: isDark && auroraColors != null
                      ? auroraColors.aurora
                      : scheme.primary,
                ),
                AppSpacing.gapXxl,
                Text(
                  '您的设备暂不支持 AI 功能',
                  style: textTheme.titleLarge,
                  textAlign: TextAlign.center,
                ),
                AppSpacing.gapLg,
                Text(
                  '您的设备暂不支持此功能：$reason',
                  style: textTheme.bodyMedium,
                  textAlign: TextAlign.center,
                ),
                AppSpacing.gapLg,
                Text(
                  'AI 功能在设备本地运行，无需联网即可使用。当前设备不满足最低运行条件，后续版本可能支持更多设备。',
                  style: textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 推理引擎不可用分支（UI-SPEC Page 2）。
class _UnavailableView extends StatelessWidget {
  final String errorDetail;
  final Future<void> Function() onRetry;

  const _UnavailableView({required this.errorDetail, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final scheme = theme.colorScheme;
    final auroraColors = theme.extension<AuroraColors>();
    final isDark = theme.brightness == Brightness.dark;

    return SafeArea(
      child: Center(
        child: SingleChildScrollView(
          child: Padding(
            padding: AppSpacing.pageHorizontal,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // 64px 加载过渡类大图标全栈级派生：暗色下走 auroraColors.aurora
                // （与 _DegradeBody 的 device_unknown 同模式），light 保持 M3 规范。
                Icon(
                  Icons.error_outline,
                  size: 64,
                  color: isDark && auroraColors != null
                      ? auroraColors.aurora
                      : scheme.primary,
                ),
                AppSpacing.gapXxl,
                Text(
                  'AI 功能暂时不可用',
                  style: textTheme.titleLarge,
                  textAlign: TextAlign.center,
                ),
                AppSpacing.gapLg,
                Text(
                  'AI 推理引擎加载失败，或设备上暂无可用模型文件。',
                  style: textTheme.bodyMedium,
                  textAlign: TextAlign.center,
                ),
                AppSpacing.gapLg,
                // 错误详情 Card（errorContainer 背景，radiusMd，md/lg 内边距）。
                Card(
                  color: scheme.errorContainer,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.md,
                      AppSpacing.lg,
                      AppSpacing.md,
                      AppSpacing.lg,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.error_outline,
                          color: scheme.error,
                          size: 20,
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: Text(
                            errorDetail,
                            style: textTheme.bodyMedium?.copyWith(
                              color: scheme.onErrorContainer,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                AppSpacing.gapLg,
                Text(
                  '请检查网络连接后重试，或前往设置查看支持的设备要求。',
                  style: textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                  textAlign: TextAlign.center,
                ),
                AppSpacing.gapXl,
                FilledButton(onPressed: onRetry, child: const Text('重试检测')),
              ],
            ),
          ),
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
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final auroraColors = theme.extension<AuroraColors>();
    final isDark = theme.brightness == Brightness.dark;
    return Card(
      margin: AppSpacing.cardMargin,
      // Card 容器全栈级派生：暗色下走 onDeep@0.08（与 CardTheme 全局派生同源），
      // light 保持 M3 stock surfaceContainer。
      color: isDark && auroraColors != null
          ? auroraColors.onDeep.withValues(alpha: 0.08)
          : scheme.surfaceContainer,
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
                                vertical: AppSpacing.spacingHalf,
                              ),
                              decoration: BoxDecoration(
                                // chip 全栈级派生：暗色下走 onDeep@0.12 + onDeep
                                // （与 _RecommendedChip / smart_reply_panel AI 徽标同源），
                                // light 保持 M3 规范 secondaryContainer。
                                color: isDark && auroraColors != null
                                    ? auroraColors.onDeep.withValues(alpha: 0.12)
                                    : scheme.secondaryContainer,
                                borderRadius: BorderRadius.circular(
                                  AppSpacing.radiusXs,
                                ),
                              ),
                              child: Text(
                                '推荐设备使用',
                                style: textTheme.bodySmall?.copyWith(
                                  color: isDark && auroraColors != null
                                      ? auroraColors.onDeep
                                      : scheme.onSecondaryContainer,
                                ),
                              ),
                            ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.xs,
                              vertical: AppSpacing.spacingHalf,
                            ),
                            decoration: BoxDecoration(
                              // chip 全栈级派生：暗色下走 onDeep@0.16
                              // （与 _SourceBadge / LinearProgressIndicator bg 同源），
                              // light 保持 M3 规范 surfaceContainerHighest。
                              color: isDark && auroraColors != null
                                  ? auroraColors.onDeep.withValues(alpha: 0.16)
                                  : scheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(
                                AppSpacing.radiusXs,
                              ),
                            ),
                            child: Text(
                              '已内置 · 免下载',
                              style: textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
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
                // 整段说明容器全栈级派生：暗色下走 onDeep@0.12 + onDeep
                // （与「推荐设备使用」chip 同源），light 保持 M3 规范。
                color: isDark && auroraColors != null
                    ? auroraColors.onDeep.withValues(alpha: 0.12)
                    : scheme.secondaryContainer,
                borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
              ),
              child: Text(
                '已随安装包内置，无需下载；首次使用端侧语义检索时自动安装'
                '（约 ${model.sizeLabel}）。',
                style: textTheme.bodyMedium?.copyWith(
                  color: isDark && auroraColors != null
                      ? auroraColors.onDeep
                      : scheme.onSecondaryContainer,
                ),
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
  Widget build(BuildContext context) =>
      Text(text, style: Theme.of(context).textTheme.titleLarge);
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
