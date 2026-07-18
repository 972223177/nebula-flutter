import 'package:flutter/material.dart';

import '../../../core/theme/app_elevation.dart';
import '../../../core/theme/app_opacity.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/letter_index_bar.dart';
import '../data/models/friend_model.dart';

/// 联系人选择列表 — 共享于抽屉列表 & 创建群聊。
///
/// 字母分组 + CircleAvatar + 可选 M3 Checkbox + 右侧字母索引。
///
/// 软分组（plan 极光主题 C）：**每个字母分组内部** 的 tile 共享
/// [groupColor] + 圆角归属形成 M3 软分组容器，替代原 [NebulaDivider] 硬
/// 分割线；**不同字母分组之间**用 [AppSpacing.sm] 隔开，不再画线。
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

/// 扁平化行描述：分组头或好友行。
/// 用于把「字母分组 Map」映射为单一 `ListView.builder` 的可回收序列。
class _Row {
  final String? letter;
  final FriendModel? friend;
  final bool isHeader;
  _Row.header(this.letter) : friend = null, isHeader = true;
  _Row.tile(this.friend) : letter = null, isHeader = false;
}

class _ContactSelectListState extends State<ContactSelectList> {
  final _scrollController = ScrollController();
  final _sectionOffsets = <String, double>{};
  String? _currentLetter;
  List<_Row> _rows = const [];

  @override
  void initState() {
    super.initState();
    _rebuild();
  }

  @override
  void didUpdateWidget(covariant ContactSelectList oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 父级刷新分组数据后必须重算偏移与扁平序列，否则字母跳转错位。
    if (oldWidget.groupedFriends != widget.groupedFriends) {
      _rebuild();
    }
  }

  /// 把分组 Map 展平为单一序列，并同步计算每个字母分组的 scroll 偏移量。
  void _rebuild() {
    _sectionOffsets.clear(); // 清掉已消失分组的残留偏移，避免字母跳转错位
    final rows = <_Row>[];
    double offset = 0;
    for (final entry in widget.groupedFriends.entries) {
      _sectionOffsets[entry.key] = offset;
      rows.add(_Row.header(entry.key));
      offset += ContactSelectList.headerH;
      for (final f in entry.value) {
        rows.add(_Row.tile(f));
        offset += ContactSelectList.tileH;
      }
    }
    _rows = rows;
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
    final scheme = theme.colorScheme;
    final groupColor = scheme.surfaceContainerLow.withValues(alpha: AppOpacity.surfaceScrim);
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
        // 左侧好友列表（ListView.builder 虚拟化，大数量可回收复用）。
        // 分隔规则（plan 极光主题 C 软分组）：
        // - **同一字母分组内**：所有 tile 共享 [groupColor] + 圆角归属
        //   形成 M3 软分组容器，不再画硬分割线。
        // - **不同字母分组之间**：用 [AppSpacing.sm] gap 隔开。
        // - 分组头紧贴分组内首个 tile（圆角归属自动衔接）。
        ListView.builder(
          controller: _scrollController,
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
          itemCount: _rows.length,
          itemBuilder: (context, index) {
            final row = _rows[index];
            if (row.isHeader) {
              // 稳定 key：_rows 重建时 Flutter 按 key 复用元素，未变分组头不重绘。
              return _SectionHeader(
                key: ValueKey('header:${row.letter}'),
                letter: row.letter!,
              );
            }
            final f = row.friend!;
            // 计算"同字母分组的首项/末项"：向上找最近的 header，作为分组的边界。
            var groupStart = index;
            while (groupStart > 0 && !_rows[groupStart - 1].isHeader) {
              groupStart--;
            }
            var groupEnd = index;
            while (groupEnd < _rows.length - 1 && !_rows[groupEnd + 1].isHeader) {
              groupEnd++;
            }
            // 不同字母分组的第一个 tile 上方插入 gap（section separator）。
            final isFirstInLetter = index == groupStart;
            final isLastInLetter = index == groupEnd;
            // 稳定 key（uid）：好友增删/重排时仅受影响项重建，其余 tile 复用。
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (isFirstInLetter) AppSpacing.gapSm,
                _FriendTile(
                  key: ValueKey('friend:${f.uid}'),
                  friend: f,
                  isChecked: widget.selectedUids.contains(f.uid),
                  showCheckbox: isSelectMode,
                  isFirstInGroup: isFirstInLetter,
                  isLastInGroup: isLastInLetter,
                  groupColor: groupColor,
                  onToggle: widget.onToggle,
                  onTap: widget.onTap,
                ),
              ],
            );
          },
        ),
        // 右侧字母索引（仅多分类时显示）
        if (letters.length > 1)
          Positioned(
            right: 2,
            top: 0,
            bottom: 0,
            child: LetterIndexBar(
              letters: letters,
              currentLetter: _currentLetter,
              onLetterChanged: (l) => _scrollToLetter(l),
            ),
          ),
      ],
    );
  }
}

// ─── 内联子组件 ───

class _SectionHeader extends StatelessWidget {
  final String letter;
  const _SectionHeader({super.key, required this.letter});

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
        child: Semantics(
          header: true,
          child: Text(
            letter,
            style: theme.textTheme.titleSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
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

  /// 分组首项（顶部带圆角）。
  final bool isFirstInGroup;

  /// 分组末项（底部带圆角）。
  final bool isLastInGroup;

  /// 软分组底色（plan 极光主题 C）。
  final Color? groupColor;

  final ValueChanged<int>? onToggle;
  final void Function(FriendModel friend)? onTap;

  const _FriendTile({
    super.key,
    required this.friend,
    required this.isChecked,
    required this.showCheckbox,
    this.isFirstInGroup = false,
    this.isLastInGroup = false,
    this.groupColor,
    this.onToggle,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    // 头像（两模式共用，外裹品牌主色微光），暗色极光品牌语言统一。
    final avatar = Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        boxShadow: AppElevation.glow(scheme.primary, opacity: 0.25, blur: 12),
      ),
      child: CircleAvatar(
        radius: 18,
        backgroundColor: scheme.primaryContainer,
        child: Text(
          friend.display.isNotEmpty ? friend.display[0].toUpperCase() : '?',
          style: TextStyle(
            color: scheme.onPrimaryContainer,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );

    // 整行点击：选择模式切 checkbox，否则走 onTap。
    // 用显式 InkWell + Row 替代 ListTile：ListTile 在桌面端 hover 高亮矩形
    // 与内容上下间距不对称（上宽下挤），自管 InkWell 可保证 hover 矩形贴合
    // 整行、内容垂直居中，消除不对称观感。
    //
    // 软分组（plan 极光主题 C）：[groupColor] + 圆角归属（[isFirstInGroup]/
    // [isLastInGroup]）形成 M3 软分组容器，替代原 [NebulaDivider] 硬分割线。
    // 圆角只在字母分组的首项/末项出现，与下一分组之间用 [AppSpacing.sm] 隔开。
    final radius = BorderRadius.only(
      topLeft: isFirstInGroup
          ? const Radius.circular(AppSpacing.radiusMd)
          : Radius.zero,
      topRight: isFirstInGroup
          ? const Radius.circular(AppSpacing.radiusMd)
          : Radius.zero,
      bottomLeft: isLastInGroup
          ? const Radius.circular(AppSpacing.radiusMd)
          : Radius.zero,
      bottomRight: isLastInGroup
          ? const Radius.circular(AppSpacing.radiusMd)
          : Radius.zero,
    );

    return SizedBox(
      height: ContactSelectList.tileH,
      child: Material(
        color: groupColor ?? Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: radius),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: showCheckbox
              ? () => onToggle?.call(friend.uid)
              : () => onTap?.call(friend),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (showCheckbox)
                  AbsorbPointer(
                    child: Checkbox(
                      value: isChecked,
                      onChanged: (_) {},
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                if (showCheckbox) const SizedBox(width: AppSpacing.sm),
                avatar,
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Text(
                    friend.display,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
