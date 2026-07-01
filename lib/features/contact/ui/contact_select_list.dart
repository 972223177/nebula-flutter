import 'package:flutter/material.dart';

import '../data/models/friend_model.dart';

/// 联系人选择列表 — 共享于抽屉列表 & 创建群聊。
///
/// 字母分组 + CircleAvatar + 可选 M3 Checkbox + 右侧字母索引。
class ContactSelectList extends StatefulWidget {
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
  final _keys = <String, GlobalKey>{};
  String? _currentLetter;

  @override
  void initState() {
    super.initState();
    // 为每个分组建 GlobalKey
    for (final letter in widget.groupedFriends.keys) {
      _keys[letter] = GlobalKey();
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToLetter(String letter) {
    final key = _keys[letter];
    if (key?.currentContext == null) return;

    _currentLetter = letter;
    Scrollable.ensureVisible(
      key!.currentContext!,
      alignment: 0, // 对齐到顶部
      duration: const Duration(milliseconds: 100),
    );
  }

  /// 根据触摸位置计算字母。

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
                key: _keys[entry.key],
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
        // 右侧字母索引
        Positioned(
          right: 2,
          top: 0,
          bottom: 0,
          child: _LetterIndexBar(
            letters: letters,
            currentLetter: _currentLetter,
            onLetterSelected: (l) {
              setState(() => _currentLetter = l);
              _scrollToLetter(l);
            },
            onDragLetter: (l) {
              setState(() => _currentLetter = l);
              _scrollToLetter(l);
            },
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
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 16, 4),
      child: Text(
        letter,
        style: theme.textTheme.titleSmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          fontWeight: FontWeight.w600,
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
    return ListTile(
      dense: true,
      leading: showCheckbox
          ? Checkbox(
              value: isChecked,
              onChanged: (_) => onToggle?.call(friend.uid),
            )
          : CircleAvatar(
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
      onTap: () {
        if (showCheckbox) {
          onToggle?.call(friend.uid);
        } else {
          onTap?.call(friend);
        }
      },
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
            mainAxisAlignment: MainAxisAlignment.center,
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
