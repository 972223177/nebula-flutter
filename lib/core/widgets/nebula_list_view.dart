import 'dart:io' show Platform;

import 'package:easy_refresh/easy_refresh.dart';
import 'package:flutter/material.dart';

import 'refresh_button.dart';

/// 统一列表容器：封装 [EasyRefresh]，提供 Material 风格的下拉刷新与上拉加载。
///
/// 设计要点：
/// - [onRefresh] 提供时显示 Material 下拉刷新头；不提供则不显示（无下拉刷新）。
/// - [onLoad] 提供时显示 Material 上拉加载尾；不提供则**没有 loadMore**（无尾部）。
///   [onLoad] 返回 `true` 表示还有更多（尾部回到 idle，可继续拉）；
///   返回 `false` 表示没有更多（尾部显示「没有更多」并禁用）。
/// - 桌面端（鼠标无法 overscroll 触发下拉）若 [onRefresh] 且 [showDesktopButton]，
///   右下角叠加一个半透明刷新按钮，保留原 [AppRefreshIndicator] 的交互兜底。
/// - 子组件自行管理 [ScrollController]（如 `reverse: true` 的聊天列表滚底）。
///
/// 用法：
/// ```dart
/// NebulaListView(
///   onRefresh: vm.refresh,            // 仅下拉刷新
///   child: ListView.builder(...),
/// )
///
/// NebulaListView(
///   onLoad: () async => notifier.loadMore(),  // 仅上拉加载
///   child: ListView.builder(...),
/// )
/// ```
class NebulaListView extends StatefulWidget {
  final Widget child;
  final Future<bool> Function()? onRefresh;
  final Future<bool> Function()? onLoad;
  final bool showDesktopButton;

  const NebulaListView({
    super.key,
    required this.child,
    this.onRefresh,
    this.onLoad,
    this.showDesktopButton = true,
  });

  static bool get isDesktop =>
      Platform.isMacOS || Platform.isWindows || Platform.isLinux;

  @override
  State<NebulaListView> createState() => _NebulaListViewState();
}

class _NebulaListViewState extends State<NebulaListView> {
  final EasyRefreshController _controller = EasyRefreshController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final refresh = widget.onRefresh;
    final load = widget.onLoad;

    final easyRefresh = EasyRefresh(
      controller: _controller,
      header: refresh != null ? const MaterialHeader() : null,
      footer: load != null ? const MaterialFooter() : null,
      onRefresh: refresh == null
          ? null
          : () async {
              await refresh();
            },
      onLoad: load == null
          ? null
          : () async {
              final hasMore = await load();
              if (!hasMore) {
                _controller.finishLoad(IndicatorResult.noMore);
              }
            },
      child: widget.child,
    );

    // 桌面端：鼠标无法 overscroll 触发下拉刷新，叠加刷新按钮兜底。
    if (refresh != null && widget.showDesktopButton && NebulaListView.isDesktop) {
      return Stack(
        children: [
          easyRefresh,
          Positioned(
            right: 16,
            bottom: 16,
            child: RefreshButton(
              onRefresh: refresh,
              showBackground: true,
            ),
          ),
        ],
      );
    }

    return easyRefresh;
  }
}
