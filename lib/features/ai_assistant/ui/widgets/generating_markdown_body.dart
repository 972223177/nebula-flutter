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
class _ThinkingIndicator extends StatefulWidget {
  const _ThinkingIndicator();

  @override
  State<_ThinkingIndicator> createState() => _ThinkingIndicatorState();
}

class _ThinkingIndicatorState extends State<_ThinkingIndicator>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat();
  }

  @override
  void dispose() {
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
