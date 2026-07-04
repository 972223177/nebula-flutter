import 'package:flutter/material.dart';

/// 字母索引导航条 — 联系人列表右侧快速跳转控件。
///
/// 支持点击与垂直拖动手势，触达目标字母时高亮。
/// 可复用场景：联系人列表、城市列表、任意字母分组的滚动列表。
class LetterIndexBar extends StatelessWidget {
  final List<String> letters;
  final String? currentLetter;
  final ValueChanged<String> onLetterSelected;
  final ValueChanged<String> onDragLetter;

  const LetterIndexBar({
    super.key,
    required this.letters,
    this.currentLetter,
    required this.onLetterSelected,
    required this.onDragLetter,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final barH = constraints.maxHeight;
        if (barH <= 0) return const SizedBox.shrink();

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
                height: (barH / letters.length).clamp(12, 22).toDouble(),
                child: Center(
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
              );
            }).toList(),
          ),
        );
      },
    );
  }

  void _onDrag(double localY, double barH) {
    final idx =
        (localY / (barH / letters.length)).floor().clamp(0, letters.length - 1);
    final letter = letters[idx];
    (letter == currentLetter ? onLetterSelected : onDragLetter).call(letter);
  }
}
