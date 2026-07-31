import 'dart:io' show Platform;

import 'package:easy_refresh/easy_refresh.dart';
import 'package:flutter/material.dart';

import 'package:nebula_flutter/core/widgets/refresh_button.dart';

/// 统一列表容器：封装 [EasyRefresh]，提供 Material 风格的下拉刷新与上拉加载。
///
/// 设计要点：
/// - [onRefresh] 提供时显示 Material 下拉刷新头；不提供则不显示（无下拉刷新）。
/// - [onLoad] 提供时显示 Material 上拉加载尾；不提供则**没有 loadMore**（无尾部）。
///   [onLoad] 返回 `true` 表示还有更多（尾部回到 idle，可继续拉）；
///   返回 `false` 表示没有更多（尾部显示「没有更多」并禁用）。
/// - [emptyBuilder] 提供时，当列表为空时自动包裹 [LayoutBuilder] +
///   [AlwaysScrollableScrollPhysics] 的 [SingleChildScrollView]，确保
///   空列表状态下仍可下拉刷新。
/// - 桌面端（鼠标无法 overscroll 触发下拉）若 [onRefresh] 且 [showDesktopButton]，
///   右下角叠加一个半透明刷新按钮，保留原 [AppRefreshIndicator] 的交互兜底。
/// - 子组件自行管理 [ScrollController]（如 `reverse: true` 的聊天列表滚底）。
///
/// 用法：
/// ```dart
/// NebulaRefreshable(
///   onRefresh: vm.refresh,            // 仅下拉刷新
///   child: ListView.builder(...),
/// )
///
/// NebulaRefreshable(
///   onLoad: () async => notifier.loadMore(),  // 仅上拉加载
///   child: ListView.builder(...),
/// )
///
/// NebulaRefreshable(
///   onRefresh: vm.refresh,
///   emptyBuilder: (_) => const EmptyState(...),  // 空列表自定义内容
///   child: ListView.builder(...),
/// )
/// ```
class NebulaRefreshable extends StatefulWidget {
  final Widget child;
  final Future<bool> Function()? onRefresh;
  final Future<bool> Function()? onLoad;
  final WidgetBuilder? emptyBuilder;
  final bool showDesktopButton;

  const NebulaRefreshable({
    super.key,
    required this.child,
    this.onRefresh,
    this.onLoad,
    this.emptyBuilder,
    this.showDesktopButton = true,
  });

  static bool get isDesktop =>
      Platform.isMacOS || Platform.isWindows || Platform.isLinux;

  @override
  State<NebulaRefreshable> createState() => _NebulaRefreshableState();
}

class _NebulaRefreshableState extends State<NebulaRefreshable> {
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

    // 空列表时保留可下拉刷新的滚动容器（AlwaysScrollableScrollPhysics）。
    final content = widget.emptyBuilder != null
        ? LayoutBuilder(
            builder: (context, constraints) {
              // 键盘弹出时 body 高度可能为 0，兜底使用屏幕高度
              final h = constraints.maxHeight > 0
                  ? constraints.maxHeight
                  : double.infinity;
              return SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                child: SizedBox(
                  height: h,
                  child: Center(child: widget.emptyBuilder!(context)),
                ),
              );
            },
          )
        : widget.child;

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
      child: content,
    );

    // 桌面端：鼠标无法 overscroll 触发下拉刷新，叠加刷新按钮兜底。
    if (refresh != null && widget.showDesktopButton && NebulaRefreshable.isDesktop) {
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
