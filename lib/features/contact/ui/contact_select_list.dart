import 'package:flutter/material.dart';

import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';
import 'package:nebula_flutter/core/theme/section_bg.dart';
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

  // 扁平化虚拟化索引：组头与好友行合并为单个 ListView.builder 序列
  // （每组 = 1 个组头 + N 个好友行），滚动时按 index 惰性构建，避免
  // 原「组内 Column 全量构建所有好友 tile」在好友多时滚动卡顿。
  List<String> _letters = const [];
  List<int> _startIndexes = const [];
  List<int> _groupSizes = const [];
  int _totalCount = 0;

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

  /// 同步计算每个字母分组的 scroll 偏移量（供右侧字母索引跳转使用）
  /// 与扁平序列的组起始 index（组头 1 项 + 好友 N 项，均惰性构建）。
  void _rebuild() {
    _sectionOffsets.clear(); // 清掉已消失分组的残留偏移，避免字母跳转错位
    _letters = widget.groupedFriends.keys.toList();
    _startIndexes = List<int>.filled(_letters.length, 0);
    _groupSizes = List<int>.filled(_letters.length, 0);
    double offset = 0;
    var index = 0;
    for (var i = 0; i < _letters.length; i++) {
      final letter = _letters[i];
      final size = widget.groupedFriends[letter]!.length;
      _sectionOffsets[letter] = offset;
      _startIndexes[i] = index;
      _groupSizes[i] = size;
      index += 1 + size; // 组头 + 该组全部好友
      offset += ContactSelectList.headerH;
      offset += size * ContactSelectList.tileH;
    }
    _totalCount = index;
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  /// 扁平化后的单行渲染：复刻原 [NebulaGroup] 软分组视觉
  /// （水平缩进 + 组底色 + 圆角归属 + 组间 gap），每行独立 [Material]。
  Widget _buildGroupItem({
    required bool isFirst,
    required bool isLast,
    required Widget child,
    double bottomGap = 0,
  }) {
    final radius = BorderRadius.only(
      topLeft: isFirst
          ? const Radius.circular(AppSpacing.radiusMd)
          : Radius.zero,
      topRight: isFirst
          ? const Radius.circular(AppSpacing.radiusMd)
          : Radius.zero,
      bottomLeft: isLast
          ? const Radius.circular(AppSpacing.radiusMd)
          : Radius.zero,
      bottomRight: isLast
          ? const Radius.circular(AppSpacing.radiusMd)
          : Radius.zero,
    );
    return Padding(
      // 复刻原结构：NebulaGroup(margin: horizontal lg) + 外层 Padding(right: lg+xs)。
      padding: EdgeInsets.only(
        right: AppSpacing.lg + AppSpacing.xs,
        bottom: bottomGap,
      ),
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
        child: Material(
          color: sectionBg(context),
          shape: RoundedRectangleBorder(borderRadius: radius),
          clipBehavior: Clip.antiAlias,
          child: child,
        ),
      ),
    );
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
        // 左侧好友列表（扁平化虚拟化：组头 + 好友行合并为单序列）。
        // 分隔规则（plan 极光主题 C 软分组）：
        // - **同一字母分组内**：组头 + 好友行通过行级 [Material]（[sectionBg]
        //   底色 + 圆角归属）共享软分组容器视觉，不再画硬分割线。
        // - **不同字母分组之间**：组尾行追加 [AppSpacing.sm] gap。
        // - 分组头紧贴组内首个好友行（圆角归属自动衔接）。
        //
        // 性能（2026-09-02）：原实现 `itemCount = 分组数`、组内用
        // [NebulaGroup(children)]（Column 非虚拟化）**全量构建组内所有好友
        // tile**，好友多时滚动无 tile 级虚拟化。现扁平化为 `组头数 + 好友总数`
        // 的惰性序列，滚动时仅构建可视行。
        ListView.builder(
          controller: _scrollController,
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
          itemCount: _totalCount,
          itemBuilder: (context, index) {
            // 定位 index 所在分组（组数 ≤ 26，倒序线性查找，开销可忽略）。
            var g = _startIndexes.length - 1;
            while (g > 0 && index < _startIndexes[g]) {
              g--;
            }
            final local = index - _startIndexes[g];
            final letter = _letters[g];
            if (local == 0) {
              final size = _groupSizes[g];
              return _buildGroupItem(
                isFirst: true,
                isLast: size == 0,
                // 空分组（组内无好友）时 header 即组尾，保留组间 gap——
                // 与原 Column「header + gapSm」行为一致。
                bottomGap: size == 0 ? AppSpacing.sm : 0,
                child: _SectionHeader(
                  key: ValueKey('header:$letter'),
                  letter: letter,
                ),
              );
            }
            final f = widget.groupedFriends[letter]![local - 1];
            final isLast = local == _groupSizes[g];
            return _buildGroupItem(
              isFirst: false,
              isLast: isLast,
              // 组尾追加组间 gap（替代原 Column 内 AppSpacing.gapSm）。
              bottomGap: isLast ? AppSpacing.sm : 0,
              child: _FriendTile(
                key: ValueKey('friend:${f.uid}'),
                friend: f,
                isChecked: widget.selectedUids.contains(f.uid),
                showCheckbox: isSelectMode,
                onToggle: widget.onToggle,
                onTap: widget.onTap,
              ),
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
    // 软分组底色 + 圆角归属交由外层行级容器统一提供（plan 极光主题 C；
    // 抽屉/建群场景为 _buildGroupItem 的行级 Material，分组容器场景为 NebulaGroup）。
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
