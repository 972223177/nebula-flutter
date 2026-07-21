import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../contact/data/repositories/friend_repository_provider.dart';
import '../../../core/theme/app_opacity.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/aurora_colors.dart';
import '../../../core/widgets/nebula_avatar.dart';
import '../../../core/widgets/nebula_list_tile.dart';
import '../../../../generated/nebula/user/user.pb.dart';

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
    if (query.trim().isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    // 软分组底色：暗色下用 onDeep@0.06 派生（与极光场 seedDeep 协调），
    // light 保持 surfaceContainerLow @ surfaceScrim。
    final auroraColors = theme.extension<AuroraColors>();
    final isDark = theme.brightness == Brightness.dark;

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

        final bg = isDark && auroraColors != null
            ? auroraColors.onDeep.withValues(alpha: 0.06)
            : scheme.surfaceContainerLow.withValues(alpha: AppOpacity.surfaceScrim);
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
                  initials: (user.username.isNotEmpty ? user.username[0] : '?')
                      .toUpperCase(),
                  foregroundColor: scheme.onPrimaryContainer,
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
