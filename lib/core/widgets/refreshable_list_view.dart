import 'package:flutter/material.dart';

import 'nebula_list_view.dart';

/// 可刷新的列表视图。
///
/// 封装 [NebulaListView] + 空列表/非空列表的分支渲染：
/// - 非空时直接展示传入的 [child]。
/// - 空列表且 [emptyBuilder] 不为 null 时，用 [SingleChildScrollView]
///   （[AlwaysScrollableScrollPhysics]）居中展示卡片，保留下拉刷新手势。
///
/// 刷新头/加载尾的样式由 [NebulaListView] 统一提供（Material 风格）。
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
  final Future<bool> Function() onRefresh;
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
    // 空列表时仍需可下拉刷新的滚动容器（AlwaysScrollableScrollPhysics）。
    final list = isEmpty && emptyBuilder != null
        ? LayoutBuilder(
            builder: (context, constraints) {
              // 键盘弹出时 body 高度可能为 0，兜底使用屏幕高度
              final h =
                  constraints.maxHeight > 0 ? constraints.maxHeight : double.infinity;
              return SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                child: SizedBox(
                  height: h,
                  child: Center(child: emptyBuilder!(context)),
                ),
              );
            },
          )
        : child;

    return NebulaListView(
      onRefresh: onRefresh,
      showDesktopButton: showDesktopButton,
      child: list,
    );
  }
}
