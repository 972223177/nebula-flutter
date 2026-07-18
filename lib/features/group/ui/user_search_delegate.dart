import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../contact/data/repositories/friend_repository_provider.dart';
import '../../../core/theme/app_elevation.dart';
import '../../../core/theme/app_opacity.dart';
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
    final scheme = Theme.of(context).colorScheme;
    final groupColor = scheme.surfaceContainerLow.withValues(alpha: AppOpacity.surfaceScrim);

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

        return ListView.builder(
          itemCount: users.length,
          itemBuilder: (context, index) {
            final user = users[index];
            final isLast = index == users.length - 1;
            return NebulaListTile(
              isFirstInGroup: index == 0,
              isLastInGroup: isLast,
              groupColor: groupColor,
              leading: Container(
                // 暗色极光：用户搜索结果头像外裹品牌主色微光，
                // 与 add_friend_page 搜索结果头像品牌语言统一。
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  boxShadow: AppElevation.glow(
                    scheme.primary,
                    opacity: 0.25,
                    blur: 12,
                  ),
                ),
                child: CircleAvatar(
                  backgroundColor: scheme.primaryContainer,
                  foregroundColor: scheme.onPrimaryContainer,
                  child: Text(
                    (user.username.isNotEmpty ? user.username[0] : '?')
                        .toUpperCase(),
                  ),
                ),
              ),
              title: Text(
                user.displayName.isNotEmpty ? user.displayName : user.username,
              ),
              subtitle: Text('UID: ${user.uid}'),
              onTap: () => close(context, {user.uid.toInt()}),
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
