import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';

import 'package:nebula_flutter/core/theme/aurora_colors.dart';

/// 生成态消息内容：Markdown 渲染 + 行尾[思考中]动态指示器。
///
/// ## P1 修复（流式全量重解析 O(n²)）
///
/// 旧实现把光标字符拼进 `MarkdownBody.data`，导致每 400ms 相位翻转
/// 都要对整段 content 重跑 Markdown 解析（与每个流式 chunk 的重解析叠加，
/// 接近 512 token 上限时整体约 O(n²)）。
///
/// 现把指示器抽成独立 [_ThinkingIndicator] 子 Widget（自带 ticker），
/// 其动画**只重建指示器自身**、不再触发 `MarkdownBody` 重解析；
/// `MarkdownBody` 仅在 `content` 真正变化（流式 chunk）时重建，
/// 且因 H2 隔离，全页同时只有一个气泡重建，不波及 ListView。
///
/// 动画结束后指示器随 [GeneratingMarkdownBody] 一并卸载，无需额外隐藏步骤。
class GeneratingMarkdownBody extends StatelessWidget {
  final String content;
  final MarkdownStyleSheet styleSheet;

  const GeneratingMarkdownBody({
    super.key,
    required this.content,
    required this.styleSheet,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        MarkdownBody(
          selectable: true,
          shrinkWrap: true,
          data: content,
          styleSheet: styleSheet,
        ),
        const _ThinkingIndicator(),
      ],
    );
  }
}

/// 生成态"思考中"指示器：三个小圆点来回浮动，像聊天 app 的"正在输入"。
///
/// 固定 30×8 尺寸，点亮过程中气泡宽度不变，消除光标闪烁带来的抖动。
/// 生成结束后随 [GeneratingMarkdownBody] 一并从 widget tree 移除。
///
/// ## PERF-04 离屏停帧（2026-08-31）
///
/// 原实现 `repeat()` 无限循环——指示器滚出视口（仍处 ListView cacheExtent
/// 内，element 未销毁）时动画仍每帧空转。Flutter 框架只对路由遮挡
/// （TickerMode）/应用后台（SchedulerBinding）自动停 ticker，滚动离屏不在
/// 其列。现监听 [Scrollable] position：滚出视口 `stop()`，滚回 `repeat()`；
/// 无 Scrollable 环境（测试直挂/独立使用）保持常开，兼容现状。
class _ThinkingIndicator extends StatefulWidget {
  const _ThinkingIndicator();

  @override
  State<_ThinkingIndicator> createState() => _ThinkingIndicatorState();
}

class _ThinkingIndicatorState extends State<_ThinkingIndicator>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  ScrollableState? _scrollable;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scrollable = Scrollable.maybeOf(context);
    if (scrollable != _scrollable) {
      _scrollable?.position.removeListener(_scheduleVisibilitySync);
      _scrollable = scrollable;
      _scrollable?.position.addListener(_scheduleVisibilitySync);
    }
    // 首帧 layout 完成后同步一次（此时才能取 render box 几何）。
    // 仅负责「离屏则 stop」——可见/无 Scrollable 保持 initState 的 repeat 原状。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncAnimationToVisibility();
    });
  }

  /// 滚动监听入口：position 同步通知时 render 几何尚未 layout 更新，
  /// 延迟到帧末再判断，避免用旧位置误判（PERF-04）。
  void _scheduleVisibilitySync() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncAnimationToVisibility();
    });
  }

  /// 根据本指示器是否仍在视口内，启停动画。
  void _syncAnimationToVisibility() {
    final renderObject = context.findRenderObject();
    final scrollable = _scrollable;
    // 无 Scrollable 环境（测试直挂/独立使用）→ 视为可见，动画常开。
    if (renderObject is! RenderBox || scrollable == null) {
      if (!_ctrl.isAnimating) _ctrl.repeat();
      return;
    }
    final scrollableRender = scrollable.context.findRenderObject();
    if (scrollableRender is! RenderBox) {
      if (!_ctrl.isAnimating) _ctrl.repeat();
      return;
    }
    final myRect =
        renderObject.localToGlobal(Offset.zero) & renderObject.size;
    final viewportRect =
        scrollableRender.localToGlobal(Offset.zero) & scrollableRender.size;
    final visible = myRect.overlaps(viewportRect);
    if (visible && !_ctrl.isAnimating) {
      _ctrl.repeat();
    } else if (!visible && _ctrl.isAnimating) {
      _ctrl.stop();
    }
  }

  @override
  void dispose() {
    // 必须移除与 didChangeDependencies 注册一致的 listener（_scheduleVisibilitySync），
    // 否则 position 残留对已 dispose State 的引用（审查 WARNING：资源未释放）。
    _scrollable?.position.removeListener(_scheduleVisibilitySync);
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    // 21-ai-aurora-home：暗色下用极光色 + 0.4↔1.0 呼吸感（与极光主场协调）。
    final isDark = theme.brightness == Brightness.dark;
    final auroraColors =
        isDark ? theme.extension<AuroraColors>() : null;
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (_, _) {
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _dot(scheme, auroraColors, 0),
            const SizedBox(width: 3),
            _dot(scheme, auroraColors, 0.15),
            const SizedBox(width: 3),
            _dot(scheme, auroraColors, 0.30),
          ],
        );
      },
    );
  }

  /// 单个浮动小圆点：固定 6×6，仅 opacity 变化，不改变布局宽度。
  /// 21-ai-aurora-home：暗色下色用 auroraColors.aurora，opacity 0.4↔1.0 呼吸感。
  Widget _dot(ColorScheme scheme, AuroraColors? auroraColors, double stagger) {
    final t = (_ctrl.value - stagger).clamp(0.0, 1.0);
    final opacity = 0.4 + 0.6 * (t < 0.5 ? 2 * t : 2 * (1 - t));
    return Opacity(
      opacity: opacity,
      child: Container(
        width: 6,
        height: 6,
        decoration: BoxDecoration(
          color: auroraColors?.aurora ?? scheme.onSurfaceVariant,
          shape: BoxShape.circle,
        ),
      ),
    );
  }
}
