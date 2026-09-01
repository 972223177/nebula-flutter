import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/services/llm/llm_providers.dart';
import 'package:nebula_flutter/core/services/llm/model_storage_repository.dart'
    show ModelLoadException;
import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';
import 'package:nebula_flutter/features/model_management/providers/model_provider.dart'
    show modelProviderProvider;

/// 「设为默认」前置完整性校验弹窗（v14，阻塞式）。
///
/// 流程：校验（loading 锁 dismiss）→ 通过 → `setDefaultModel`（写配置 +
/// 热卸载 chat 槽）→ `pop(true)`；失败 → 弹窗内展示错误（不 pop 靠外部
/// toast，见 dialog-dismiss-policy），提供「关闭」与「重新下载」引导。
///
/// 两个「设为默认」入口（DetectedModelCard / ModelDownloadCard 的
/// _DownloadedActions）统一走本 helper，保证验证前置不遗漏。
///
/// 返回 `true` 表示校验通过且已设为默认。
Future<bool> showVerifyAndSetDefaultDialog(
  BuildContext context,
  WidgetRef ref, {
  required String modelId,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    // 阻塞式：校验期间遮罩点击/返回键均不可关（防重复提交/状态悬空）。
    barrierDismissible: false,
    builder: (_) => _VerifySetDefaultDialog(modelId: modelId),
  );
  return ok ?? false;
}

enum _Stage { verifying, error }

class _VerifySetDefaultDialog extends ConsumerStatefulWidget {
  const _VerifySetDefaultDialog({required this.modelId});

  final String modelId;

  @override
  ConsumerState<_VerifySetDefaultDialog> createState() =>
      _VerifySetDefaultDialogState();
}

class _VerifySetDefaultDialogState
    extends ConsumerState<_VerifySetDefaultDialog> {
  _Stage _stage = _Stage.verifying;
  String _errorText = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _run();
    });
  }

  Future<void> _run() async {
    try {
      final storage = ref.read(modelStorageRepositoryProvider);
      final verifier = ref.read(modelIntegrityVerifierProvider);
      final path = await storage.finalPathForId(widget.modelId);
      await verifier.verify(id: widget.modelId, file: File(path));
      // 校验通过才写默认（阻塞式语义）+ 热卸载 chat 槽。
      await ref
          .read(modelProviderProvider.notifier)
          .setDefaultModel(widget.modelId);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on ModelLoadException catch (e) {
      if (!mounted) return;
      setState(() {
        _stage = _Stage.error;
        _errorText = e.message;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _stage = _Stage.error;
        _errorText = '完整性校验失败: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final auroraColors = theme.extension<AuroraColors>();
    // 加载过渡类派生（模式 D）：暗色 spinner 走 aurora，light 保持 primary。
    final spinnerColor = isDark && auroraColors != null
        ? auroraColors.aurora
        : scheme.primary;
    // error 态允许遮罩/返回关闭；verifying 态锁定（dialog-dismiss-policy）。
    final canDismiss = _stage == _Stage.error;

    return PopScope(
      canPop: canDismiss,
      child: AlertDialog(
        title: Text(_stage == _Stage.verifying ? '设为默认模型' : '校验失败'),
        content: _stage == _Stage.verifying
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      color: spinnerColor,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  const Expanded(child: Text('正在校验模型完整性…')),
                ],
              )
            : Text(_errorText, style: theme.textTheme.bodyMedium),
        actions: _stage == _Stage.verifying
            ? const []
            : [
                // 仅「关闭」：两张卡片均位于模型设置页，重下可直接在页面操作。
                TextButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  child: const Text('关闭'),
                ),
              ],
      ),
    );
  }
}
