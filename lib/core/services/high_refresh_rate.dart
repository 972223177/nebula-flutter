import 'dart:io';

import 'package:flutter_displaymode/flutter_displaymode.dart';

import 'package:nebula_flutter/core/utils/nebula_logger.dart';

const _log = NebulaLogger('HighRefreshRate');

/// 应用侧高刷兜底(2026-09-07 真机反馈:120Hz 屏幕只跑到 60Hz)。
///
/// 背景:Flutter 引擎(Android)默认按"最高分辨率中的最高刷新率"选择
/// 显示模式,但多数国产 ROM 的"智能/动态刷新率"策略会按应用名单把
/// 第三方应用压回 60Hz。本服务在 Android 上**显式**请求设备支持的最高
/// 刷新率模式(底层设置 `Window.preferredDisplayModeId`),多数 ROM 会
/// 尊重应用的显式请求,覆盖策略默认值。
///
/// 失败安全:任何异常(平台不支持/模式请求被拒/插件异常)只记日志、
/// 绝不阻断启动——高刷是体验增强,不是功能依赖。
///
/// [isAndroid] / [requestHighestRefreshRate] 为测试注入点。
Future<void> enableHighRefreshRate({
  bool? isAndroid,
  Future<void> Function()? requestHighestRefreshRate,
}) async {
  final onAndroid = isAndroid ?? Platform.isAndroid;
  if (!onAndroid) return;
  try {
    await (requestHighestRefreshRate ?? FlutterDisplayMode.setHighRefreshRate)();
    _log.debug('已请求最高刷新率显示模式');
  } catch (e) {
    _log.debug('请求高刷模式失败(忽略,不影响启动): $e');
  }
}
