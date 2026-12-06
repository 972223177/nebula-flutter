import 'package:flutter/material.dart';

import 'package:nebula_flutter/core/theme/app_motion.dart';
import 'package:nebula_flutter/core/theme/theme_profile.dart';

/// 字母索引导航条 — 联系人列表右侧快速跳转控件。
///
/// 支持点击与垂直拖动手势，触达目标字母时高亮。
/// 可复用场景：联系人列表、城市列表、任意字母分组的滚动列表。
class LetterIndexBar extends StatelessWidget {
  final List<String> letters;
  final String? currentLetter;
  final ValueChanged<String> onLetterChanged;

  const LetterIndexBar({
    super.key,
    required this.letters,
    this.currentLetter,
    required this.onLetterChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final barH = constraints.maxHeight;
        if (barH <= 0) return const SizedBox.shrink();
        // 每个字母均分整个索引条高度：渲染高度必须与命中算法一致，
        // 否则「点 A 高亮 C」的跳转错位（原实现渲染用 clamp(12,22)、命中用均分，二者脱节）。
        final itemH = barH / letters.length;

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onVerticalDragStart: (d) => _onDrag(d.localPosition.dy, barH),
          onVerticalDragUpdate: (d) => _onDrag(d.localPosition.dy, barH),
          onTapUp: (d) => _onDrag(d.localPosition.dy, barH),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.start,
            children: letters.map((l) {
              final isActive = l == currentLetter;
              return SizedBox(
                width: 28,
                height: itemH,
                child: Center(
                  child: AnimatedContainer(
                    duration: AppMotion.fast,
                    width: isActive ? 20 : null,
                    height: isActive ? 20 : null,
                    alignment: Alignment.center,
                    // 当前字母：品牌主色圆形高亮 + 极光光晕，建立跳转焦点。
                    decoration: isActive
                        ? BoxDecoration(
                            color: theme.colorScheme.primary.withValues(alpha: 0.18),
                            shape: BoxShape.circle,
                            boxShadow: context.elevationTokens.glow(
                              theme.colorScheme.primary,
                              opacity: 0.35,
                              blur: 12,
                            ),
                          )
                        : null,
                    child: Text(
                      l,
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontSize: 11,
                        fontWeight: isActive ? FontWeight.w700 : FontWeight.w400,
                        color: isActive
                            ? theme.colorScheme.primary
                            : theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        );
      },
    );
  }

  /// 根据索引条内局部 y 坐标计算命中的字母（均分命中，与渲染高度一致）。
  @visibleForTesting
  String? letterAt(double localY, double barH) {
    if (letters.isEmpty || barH <= 0) return null;
    final itemH = barH / letters.length;
    final idx = (localY / itemH).floor().clamp(0, letters.length - 1);
    return letters[idx];
  }

  void _onDrag(double localY, double barH) {
    final letter = letterAt(localY, barH);
    if (letter != null) onLetterChanged.call(letter);
  }
}
