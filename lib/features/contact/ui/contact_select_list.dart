import 'package:flutter/material.dart';

import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';
import 'package:nebula_flutter/core/widgets/letter_index_bar.dart';
import 'package:nebula_flutter/core/widgets/nebula_avatar.dart';
import 'package:nebula_flutter/core/widgets/nebula_group.dart';
import 'package:nebula_flutter/core/models/friend_model.dart';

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

class _ContactSelectListState extends State<ContactSelectList> {
  final _scrollController = ScrollController();
  final _sectionOffsets = <String, double>{};
  String? _currentLetter;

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

  /// 同步计算每个字母分组的 scroll 偏移量（供右侧字母索引跳转使用）。
  void _rebuild() {
    _sectionOffsets.clear(); // 清掉已消失分组的残留偏移，避免字母跳转错位
    double offset = 0;
    for (final entry in widget.groupedFriends.entries) {
      _sectionOffsets[entry.key] = offset;
      offset += ContactSelectList.headerH;
      offset += entry.value.length * ContactSelectList.tileH;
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
        // 左侧好友列表（ListView.builder 虚拟化，大数量可回收复用）。
        // 分隔规则（plan 极光主题 C 软分组）：
        // - **同一字母分组内**：所有 tile 通过 [NebulaGroup] 共享软分组底色 +
        //   圆角归属形成 M3 软分组容器，不再画硬分割线。
        // - **不同字母分组之间**：用 [AppSpacing.gapSm] gap 隔开。
        // - 分组头紧贴分组内首个 tile（圆角归属自动衔接）。
        ListView.builder(
          controller: _scrollController,
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
          itemCount: widget.groupedFriends.length,
          itemBuilder: (context, index) {
            final entry = widget.groupedFriends.entries.elementAt(index);
            final letter = entry.key;
            final friends = entry.value;
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // 卡片右内缩 22dp，给右侧 LetterIndexBar（28dp + right:2）让出 8dp gap，
                // 避免 T 字符中心压在卡片右边缘造成视觉粘连。
                Padding(
                  padding: const EdgeInsets.only(right: AppSpacing.lg + AppSpacing.xs),
                  child: NebulaGroup(
                    children: [
                      _SectionHeader(
                        key: ValueKey('header:$letter'),
                        letter: letter,
                      ),
                      for (final f in friends)
                        _FriendTile(
                          key: ValueKey('friend:${f.uid}'),
                          friend: f,
                          isChecked: widget.selectedUids.contains(f.uid),
                          showCheckbox: isSelectMode,
                          onToggle: widget.onToggle,
                          onTap: widget.onTap,
                        ),
                    ],
                  ),
                ),
                AppSpacing.gapSm,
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
    return Padding(
      // M3: 列表分区头与 tile 水平对齐（16dp），顶部 12dp / 底部 4dp
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg, // 16，与 tile 水平对齐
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
    super.key,
    required this.friend,
    required this.isChecked,
    required this.showCheckbox,
    this.onToggle,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    // 头像全栈级派生：暗色下走 onDeep@0.16 + onDeep（leading 容器同源），
    // light 保持 M3 规范 primaryContainer / onPrimaryContainer。
    final auroraColors = theme.extension<AuroraColors>();
    final isDark = theme.brightness == Brightness.dark;
    final avatarBg = isDark && auroraColors != null
        ? auroraColors.onDeep.withValues(alpha: 0.16)
        : scheme.primaryContainer;
    final avatarFg = isDark && auroraColors != null
        ? auroraColors.onDeep
        : scheme.onPrimaryContainer;

    // 头像（两模式共用，外裹品牌主色微光），暗色极光品牌语言统一。
    final avatar = NebulaAvatar(
      radius: 18,
      glowOpacity: 0.25,
      glowBlur: 12,
      initials: friend.display.isNotEmpty
          ? friend.display[0].toUpperCase()
          : null,
      backgroundColor: avatarBg,
      textStyle: TextStyle(
        color: avatarFg,
        fontSize: 13,
        fontWeight: FontWeight.w600,
      ),
    );

    // 整行点击：选择模式切 checkbox，否则走 onTap。
    // 用显式 InkWell + Row 替代 ListTile：ListTile 在桌面端 hover 高亮矩形
    // 与内容上下间距不对称（上宽下挤），自管 InkWell 可保证 hover 矩形贴合
    // 整行、内容垂直居中，消除不对称观感。
    //
    // 软分组底色 + 圆角归属交由外层 [NebulaGroup] 统一提供（plan 极光主题 C）。
    return SizedBox(
      height: ContactSelectList.tileH,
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
                child: Tooltip(
                  message: friend.display,
                  child: Text(
                    friend.display,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w500,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
