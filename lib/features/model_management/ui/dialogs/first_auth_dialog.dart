import 'package:flutter/material.dart';
import 'package:nebula_flutter/core/widgets/nebula_dialog.dart';

/// 首次授权 Dialog — 使用 NebulaDialog.show 统一入口。
///
/// 返回 `true` 表示同意并启用，`false` 表示暂不使用。
Future<bool> showFirstAuthDialog(BuildContext context) async {
  final result = await NebulaDialog.show(
    context,
    title: '启用 AI 智能回复',
    message: 'AI 在设备本地运行，不上传任何消息。AI 生成内容仅供参考，'
        '不代表官方观点。',
    confirmText: '同意并启用',
    cancelText: '暂不使用',
    barrierDismissible: false,  // ★ 保留：auth 入口强制选择
  );
  return result;
}
