import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/features/contact/data/repositories/friend_repository_provider.dart';
import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';
import 'package:nebula_flutter/core/theme/section_bg.dart';
import 'package:nebula_flutter/core/widgets/nebula_avatar.dart';
import 'package:nebula_flutter/core/widgets/nebula_list_tile.dart';
import 'package:nebula_flutter/generated/nebula/user/user.pb.dart';

/// 用户搜索选择器（Phase 3）。
///
/// Flutter SearchDelegate，输入关键词 → 调用 FriendRepository.searchUser
/// → 展示结果列表 → 多选好友。
///
/// 软分组（plan 极光主题 C）：所有结果 tile 共享 [groupColor] + 圆角归属
/// 形成 M3 软分组容器，替代原 [ListView.separated] + [NebulaDivider] 硬
/// 分割线。
class UserSearchDelegate extends SearchDelegate<Set<int>> {
  /// 按 query 缓存搜索 Future，避免 [buildSuggestions]/[buildResults] 每次
  /// 重建都重新触发搜索（UI_CODE_REVIEW 2.3）。query 变化时才重新搜索。
  Future<SearchUserResp>? _searchFuture;
  String? _lastQuery;

  Future<SearchUserResp> _cachedSearch(BuildContext context) {
    final q = query.trim();
    if (_searchFuture == null || _lastQuery != q) {
      _lastQuery = q;
      _searchFuture = _search(context);
    }
    return _searchFuture!;
  }

  @override
  String get searchFieldLabel => '搜索好友';

  @override
  List<Widget>? buildActions(BuildContext context) {
    return [
      IconButton(icon: const Icon(Icons.clear), onPressed: () => query = ''),
    ];
  }

  @override
  Widget? buildLeading(BuildContext context) {
    return IconButton(
      icon: const Icon(Icons.arrow_back),
      onPressed: () => close(context, {}),
    );
  }

  @override
  Widget buildResults(BuildContext context) => _buildSearchResults(context);

  @override
  Widget buildSuggestions(BuildContext context) {
    if (query.trim().isEmpty) {
      return const Center(child: Text('输入关键词搜索好友'));
    }
    return _buildSearchResults(context);
  }

  Widget _buildSearchResults(BuildContext context) {
    // 头像全栈级派生：暗色下走 onDeep@0.16 + onDeep（与 _RecommendedChip /
    // 群主 chip / friend_request 接受 icon 同源），light 保持 M3 规范
    // primaryContainer / onPrimaryContainer。
    final theme = Theme.of(context);
    final auroraColors = theme.extension<AuroraColors>();
    final isDark = theme.brightness == Brightness.dark;
    final avatarBg = isDark && auroraColors != null
        ? auroraColors.onDeep.withValues(alpha: 0.16)
        : theme.colorScheme.primaryContainer;
    final avatarFg = isDark && auroraColors != null
        ? auroraColors.onDeep
        : theme.colorScheme.onPrimaryContainer;
    if (query.trim().isEmpty) return const SizedBox.shrink();

    return FutureBuilder<SearchUserResp>(
      future: _cachedSearch(context),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return Center(child: Text('搜索失败: ${snapshot.error}'));
        }
        final users = snapshot.data?.users ?? [];
        if (users.isEmpty) {
          return const Center(child: Text('未找到相关用户'));
        }

        final bg = sectionBg(context);
        return ListView.builder(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
          itemCount: users.length,
          itemBuilder: (context, index) {
            final user = users[index];
            final isFirst = index == 0;
            final isLast = index == users.length - 1;
            return Container(
              margin: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
              child: NebulaListTile(
                backgroundColor: bg,
                isFirstInGroup: isFirst,
                isLastInGroup: isLast,
                leading: NebulaAvatar(
                  radius: 20,
                  glowOpacity: 0.25,
                  glowBlur: 12,
                  initials: user.username.isNotEmpty
                      ? user.username[0].toUpperCase()
                      : null,
                  backgroundColor: avatarBg,
                  foregroundColor: avatarFg,
                ),
                title: Text(
                  user.displayName.isNotEmpty ? user.displayName : user.username,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                titleTooltip: user.displayName.isNotEmpty
                    ? user.displayName
                    : user.username,
                subtitle: Text('UID: ${user.uid}'),
                onTap: () => close(context, {user.uid.toInt()}),
              ),
            );
          },
        );
      },
    );
  }

  Future<SearchUserResp> _search(BuildContext context) {
    final container = ProviderScope.containerOf(context);
    final repo = container.read(friendRepositoryProvider);
    return repo.searchUser(query.trim());
  }
}
