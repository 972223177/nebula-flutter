import 'package:flutter/material.dart';

import 'app_refresh_indicator.dart';

/// 可刷新的列表视图。
///
/// 封装 [AppRefreshIndicator] + 空列表/非空列表的分支渲染：
/// - 非空时直接展示传入的 [child]。
/// - 空列表且 [emptyBuilder] 不为 null 时，用 [SingleChildScrollView]
///   居中展示卡片（支持下拉刷新手势）。
///
/// [showDesktopButton] 控制桌面端是否显示叠加刷新按钮。
///
/// 用法：
/// ```dart
/// RefreshableListView(
///   onRefresh: vm.refresh,
///   isEmpty: conversations.isEmpty,
///   emptyBuilder: (_) => const EmptyState(...),
///   child: ListView.builder(...),
/// )
/// ```
class RefreshableListView extends StatelessWidget {
  final Future<void> Function() onRefresh;
  final bool isEmpty;
  final Widget child;
  final WidgetBuilder? emptyBuilder;
  final bool showDesktopButton;

  const RefreshableListView({
    super.key,
    required this.onRefresh,
    required this.isEmpty,
    required this.child,
    this.emptyBuilder,
    this.showDesktopButton = true,
  });

  @override
  Widget build(BuildContext context) {
    return AppRefreshIndicator(
      onRefresh: onRefresh,
      showDesktopButton: showDesktopButton,
      child: isEmpty && emptyBuilder != null
          ? LayoutBuilder(
              builder: (context, constraints) {
                return SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  child: SizedBox(
                    height: constraints.maxHeight,
                    child: Center(child: emptyBuilder!(context)),
                  ),
                );
              },
            )
          : child,
    );
  }
}
