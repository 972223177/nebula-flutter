import 'package:flutter/material.dart';
import 'package:nebula_flutter/core/widgets/nebula_dialog.dart';

/// 蜂窝网络下载确认弹窗。
Future<bool> showCellularConfirmDialog(BuildContext context, {
  required String modelName,
  required String size,
  VoidCallback? onConfirm,
}) async {
  final ok = await NebulaDialog.confirm(
    context,
    title: '使用蜂窝网络下载？',
    message: '当前为蜂窝网络，下载可能消耗流量。是否继续下载 $modelName（$size）？',
    confirmText: '继续下载',
    cancelText: '取消',
  );
  if (ok) onConfirm?.call();
  return ok;
}

/// 磁盘空间不足弹窗。
Future<void> showDiskSpaceDialog(BuildContext context, {
  required String neededGb,
  required String availableGb,
}) async {
  await NebulaDialog.confirm(
    context,
    title: '存储空间不足',
    message: '下载模型需要 $neededGb GB，当前可用 $availableGb GB。'
        '请清理空间后重试。',
    confirmText: '我知道了',
    hideCancel: true,
  );
}

/// 运行内存不足弹窗。
Future<void> showRamShortageDialog(BuildContext context, {
  required String neededMb,
  required String availableMb,
}) async {
  await NebulaDialog.confirm(
    context,
    title: '运行内存不足',
    message: '加载该模型需要约 $neededMb MB 可用内存，当前仅 $availableMb MB。'
        '内存不足将导致下载后无法加载运行，已阻止本次下载。'
        '建议选择更小体积的模型，或释放内存后重试。',
    confirmText: '我知道了',
    hideCancel: true,
  );
}

/// 后台暂停提示弹窗。
Future<void> showBackgroundPauseDialog(BuildContext context) async {
  await NebulaDialog.confirm(
    context,
    title: '下载已暂停',
    message: 'App 进入后台，下载已自动暂停。返回前台后将自动继续。',
    confirmText: '好的',
    hideCancel: true,
  );
}

/// 大文件内存风险提示弹窗。
Future<void> showLargeFileRiskDialog(BuildContext context) async {
  await NebulaDialog.confirm(
    context,
    title: '大文件内存风险提示',
    message: '大于 2GB 的模型文件在加载时会占用大量内存，可能导致设备卡顿或'
        '应用崩溃。建议优先使用本页提供的轻量模型（≤700MB）。',
    confirmText: '我知道了',
    hideCancel: true,
    contentSlot: (_) => const Padding(
      padding: EdgeInsets.only(bottom: 16),
      child: Icon(Icons.warning_amber_rounded),
    ),
  );
}
