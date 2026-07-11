import 'package:flutter/material.dart';

import '../theme/app_spacing.dart';

/// 侧滑操作规格。
class SwipeActionSpec {
  final Color background;
  final Color foreground;
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const SwipeActionSpec({
    required this.background,
    required this.foreground,
    required this.icon,
    required this.label,
    required this.onTap,
  });
}

/// 受控的左滑操作层。完全无状态，所有动画/进度由父级管理。
class SwipeLayer extends StatelessWidget {
  final double progress; // 0..1
  final SwipeActionSpec action;
  final double actionWidth;
  final ValueChanged<double> onDragUpdate;
  final VoidCallback onDragStart;
  final VoidCallback onDragEnd;
  final Widget child;

  const SwipeLayer({
    super.key,
    required this.progress,
    required this.action,
    required this.actionWidth,
    required this.onDragUpdate,
    required this.onDragStart,
    required this.onDragEnd,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    // 关键: 用 IntrinsicHeight 强制 Stack 的高度 = 前景 Card 的实际高度,
    // 背景 Container 通过 Positioned.fill 跟随该高度,不再溢出.
    return IntrinsicHeight(
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // 背景层：露出删除按钮
          // M3: clipBehavior.antiAlias 防止 Card 投影与红色背景混合形成"伪边框"
          Positioned.fill(
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md, // 12dp
                vertical: AppSpacing.xs, // 4dp (与 Card margin 一致)
              ),
              child: Container(
                alignment: Alignment.centerRight,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: action.background,
                  borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                ),
                child: SizedBox(
                  width: actionWidth,
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: action.onTap,
                      borderRadius: const BorderRadius.horizontal(
                        left: Radius.circular(AppSpacing.radiusMd),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(action.icon, color: action.foreground),
                          const SizedBox(height: AppSpacing.xs),
                          Text(
                            action.label,
                            style: Theme.of(context)
                                .textTheme
                                .labelSmall
                                ?.copyWith(
                              color: action.foreground,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          // 前景：可滑动的 tile（受 progress 控制）
          Transform.translate(
            offset: Offset(-progress * actionWidth, 0),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragStart: (_) => onDragStart(),
              onHorizontalDragUpdate: (details) {
                final delta = -details.primaryDelta! / actionWidth;
                onDragUpdate(progress + delta);
              },
              onHorizontalDragEnd: (_) => onDragEnd(),
              child: child,
            ),
          ),
        ],
      ),
    );
  }
}
