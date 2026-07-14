import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 侧滑拖拽中标志。
///
/// 拖拽开始时由 [ConversationTile] 置为 `true`，[ConversationListPage]
/// 据此把父 `ListView` 的 `physics` 切到 [NeverScrollableScrollPhysics]，
/// 避免水平拖拽与列表纵向滚动在手势竞技场中互相争抢
/// （斜向滑动横向展开不稳定 / 已展开侧滑时列表仍可纵向滚产生抖动）。
/// 拖拽结束（`onDragEnd`）置回 `false` 恢复可滚。
///
/// 这是 flutter_slidable 等成熟侧滑库「拖拽期间锁定父滚动」思路的等价实现：
/// 不重写手势识别器，而是通过共享状态在拖拽窗口内禁用父列表滚动。
class SwipeDraggingNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  /// 设置拖拽标志（state 为 protected，统一经此方法写入）。
  void setDragging(bool value) => state = value;
}

final swipeDraggingProvider =
    NotifierProvider<SwipeDraggingNotifier, bool>(SwipeDraggingNotifier.new);
