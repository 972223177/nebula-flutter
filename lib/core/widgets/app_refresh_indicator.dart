import 'dart:io' show Platform;

import 'package:flutter/material.dart';

/// 跨平台刷新包装器。
///
/// - **移动端**（Android/iOS）：使用 [RefreshIndicator] 下拉刷新。
/// - **桌面端**（macOS/Windows/Linux）：无 RefreshIndicator（鼠标无法触发 overscroll）。
///   若 [showDesktopButton] 为 true，在右上角叠加一个半透明刷新按钮。
///   页面已有 AppBar 刷新按钮时应传 `false`，避免遮挡内容。
class AppRefreshIndicator extends StatelessWidget {
  final Future<void> Function() onRefresh;
  final Widget child;
  final bool showDesktopButton;

  const AppRefreshIndicator({
    super.key,
    required this.onRefresh,
    required this.child,
    this.showDesktopButton = true,
  });

  static bool get isDesktop =>
      Platform.isMacOS || Platform.isWindows || Platform.isLinux;

  @override
  Widget build(BuildContext context) {
    if (isDesktop && showDesktopButton) {
      return Stack(
        children: [
          child,
          Positioned(
            right: 16,
            bottom: 16,
            child: Material(
              color: Colors.transparent,
              child: IconButton(
                style: IconButton.styleFrom(
                  backgroundColor:
                      Theme.of(context).colorScheme.surfaceContainerHighest
                          .withValues(alpha: 0.7),
                ),
                icon: Icon(
                  Icons.refresh,
                  size: 20,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                tooltip: '刷新',
                onPressed: onRefresh,
              ),
            ),
          ),
        ],
      );
    }
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: child,
    );
  }
}
