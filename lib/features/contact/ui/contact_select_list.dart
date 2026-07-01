import 'package:flutter/material.dart';

import '../../../core/theme/app_spacing.dart';
import '../data/models/friend_model.dart';

/// 联系人选择列表 — 共享于抽屉列表 & 创建群聊。
///
/// 字母分组 + CircleAvatar + 可选 M3 Checkbox + 右侧字母索引。
class ContactSelectList extends StatefulWidget {
  static const headerH = 38.0;
  static const tileH = 48.0;

  final Map<String, List<FriendModel>> groupedFriends;
  final Set<int> selectedUids;
  final ValueChanged<int>? onToggle;
  final void Function(FriendModel friend)? onTap;

  const ContactSelectList({
    super.key,
    required this.groupedFriends,
    this.selectedUids = const {},
    this.onToggle,
    this.onTap,
  });

  @override
  State<ContactSelectList> createState() => _ContactSelectListState();
}

class _ContactSelectListState extends State<ContactSelectList> {
  final _scrollController = ScrollController();
  final _sectionOffsets = <String, double>{};
  String? _currentLetter;

  @override
  void initState() {
    super.initState();
    _computeOffsets();
  }

  /// 按分组顺序预计算每个字母分组的 scroll 偏移量。
  void _computeOffsets() {
    _sectionOffsets.clear();
    double offset = 0;
    for (final entry in widget.groupedFriends.entries) {
      _sectionOffsets[entry.key] = offset;
      // 分组头 + N 个联系人
      offset += ContactSelectList.headerH + entry.value.length * ContactSelectList.tileH;
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToLetter(String letter) {
    final target = _sectionOffsets[letter];
    if (target == null) return;
    _currentLetter = letter;
    final maxScroll = _scrollController.position.maxScrollExtent;
    _scrollController.animateTo(
      target.clamp(0, maxScroll),
      duration: const Duration(milliseconds: 100),
      curve: Curves.easeOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final letters = widget.groupedFriends.keys.toList();
    final isSelectMode = widget.onToggle != null;

    if (letters.isEmpty) {
      return Center(
        child: Text(
          '暂无好友',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }

    return Stack(
      children: [
        // 左侧好友列表
        ListView(
          controller: _scrollController,
          children: [
            for (final entry in widget.groupedFriends.entries)
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _SectionHeader(letter: entry.key),
                  for (final f in entry.value)
                    _FriendTile(
                      friend: f,
                      isChecked: widget.selectedUids.contains(f.uid),
                      showCheckbox: isSelectMode,
                      onToggle: widget.onToggle,
                      onTap: widget.onTap,
                    ),
                ],
              ),
          ],
        ),
        // 右侧字母索引（仅多分类时显示）
        if (letters.length > 1)
          Positioned(
            right: 2,
            top: 0,
            bottom: 0,
            child: _LetterIndexBar(
              letters: letters,
              currentLetter: _currentLetter,
              onLetterSelected: (l) => _scrollToLetter(l),
              onDragLetter: (l) => _scrollToLetter(l),
            ),
          ),
      ],
    );
  }
}

// ─── 内联子组件 ───

class _SectionHeader extends StatelessWidget {
  final String letter;
  const _SectionHeader({required this.letter});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      height: ContactSelectList.headerH,
      child: Padding(
        // M3: 列表分区头 20dp 左对齐 / 12dp 上 / 16dp 右 / 4dp 下
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.xl - AppSpacing.xs, // 20
          AppSpacing.md, // 12
          AppSpacing.lg, // 16
          AppSpacing.xs, // 4
        ),
        child: Text(
          letter,
          style: theme.textTheme.titleSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _FriendTile extends StatelessWidget {
  final FriendModel friend;
  final bool isChecked;
  final bool showCheckbox;
  final ValueChanged<int>? onToggle;
  final void Function(FriendModel friend)? onTap;

  const _FriendTile({
    required this.friend,
    required this.isChecked,
    required this.showCheckbox,
    this.onToggle,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    // 选择模式 → CheckboxListTile（M3），头像保留在 secondary
    if (showCheckbox) {
      return SizedBox(
        height: ContactSelectList.tileH,
        child: CheckboxListTile(
          dense: true,
          value: isChecked,
          onChanged: (_) => onToggle?.call(friend.uid),
          secondary: CircleAvatar(
            radius: 18,
            backgroundColor: theme.colorScheme.primaryContainer,
            child: Text(
              friend.display.isNotEmpty
                  ? friend.display[0].toUpperCase()
                  : '?',
              style: TextStyle(
                color: theme.colorScheme.onPrimaryContainer,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          title: Text(
            friend.display,
            style: theme.textTheme.bodyMedium
                ?.copyWith(fontWeight: FontWeight.w500),
          ),
        ),
      );
    }

    // 非选择模式 → 普通 ListTile
    return SizedBox(
      height: ContactSelectList.tileH,
      child: ListTile(
        dense: true,
        leading: CircleAvatar(
          radius: 18,
          backgroundColor: theme.colorScheme.primaryContainer,
          child: Text(
            friend.display.isNotEmpty
                ? friend.display[0].toUpperCase()
                : '?',
            style: TextStyle(
              color: theme.colorScheme.onPrimaryContainer,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        title: Text(
          friend.display,
          style: theme.textTheme.bodyMedium
              ?.copyWith(fontWeight: FontWeight.w500),
        ),
        onTap: () => onTap?.call(friend),
      ),
    );
  }
}

// ─── 字母索引条 ───

class _LetterIndexBar extends StatelessWidget {
  final List<String> letters;
  final String? currentLetter;
  final ValueChanged<String> onLetterSelected;
  final ValueChanged<String> onDragLetter;

  const _LetterIndexBar({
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
