import 'package:flutter/material.dart';

import 'app_refresh_indicator.dart';

/// 可刷新的列表视图。
///
/// 封装 [AppRefreshIndicator] + 空列表/非空列表的分支渲染：
/// - 非空时直接展示传入的 [child]（ListView 或 ListView.builder）。
/// - 空列表且 [emptyBuilder] 不为 null 时，卡片居中展示。
///
/// [showDesktopButton] 控制桌面端是否显示叠加刷新按钮，
/// 页面已有 AppBar 刷新按钮时应传 `false`。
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
                return ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: [
                    SizedBox(
                      height: constraints.maxHeight * 0.28,
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: emptyBuilder!(context),
                    ),
                  ],
                );
              },
            )
          : child,
    );
  }
}
