import 'package:flutter/material.dart';
import 'package:shimmer/shimmer.dart';

import 'package:nebula_flutter/core/widgets/nebula_avatar.dart';
import 'package:nebula_flutter/core/widgets/nebula_list_tile.dart';

/// Shimmer 骨架屏列表组件。
///
/// 通用 loading 占位，用于 conversation/chat/contact 列表页。
///
/// **使用原则**：
/// - 整页/大区域列表 loading 用骨架屏（用户体验更好，提前感知布局）
/// - 按钮内 / 小区域 / splash 用 `CircularProgressIndicator`（骨架屏反而突兀）
///
/// **暗色极光视觉规范（plan PR1B）**：
/// - `baseColor` 走 `scheme.primary @ 5%`（极淡主色底，与列表骨架同源）；
/// - `highlightColor` 走 `scheme.primary @ 15%`（极光闪烁主色）；
/// - 替代原 M3 stock 的 `surfaceContainerHighest / primaryContainer` 灰底，
///   让骨架屏与极光语言一致。
class ShimmerList extends StatelessWidget {
  final int itemCount;
  final Widget Function(int index) builder;

  const ShimmerList({
    super.key,
    required this.itemCount,
    required this.builder,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Shimmer.fromColors(
      // 极光派生：primary 主色 5% 透明度作底，比 surfaceContainerHighest 更
      // 与极光语言对齐；highlightColor 走 primary 15%，保留「主色脉冲」
      // 的视觉感。
      baseColor: scheme.primary.withValues(alpha: 0.05),
      highlightColor: scheme.primary.withValues(alpha: 0.15),
      child: ListView.builder(
        padding: const EdgeInsets.symmetric(vertical: 4),
        itemCount: itemCount,
        physics: const NeverScrollableScrollPhysics(),
        itemBuilder: (context, index) => builder(index),
      ),
    );
  }
}

/// 会话列表骨架项 — 用 [NebulaListTile] 替代原 `Card(ListTile)`，避免
/// 极光主场下 M3 stock 卡片化的视觉割裂。
class ShimmerConversationTile extends StatelessWidget {
  const ShimmerConversationTile({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return NebulaListTile(
      leading: NebulaAvatar(
        radius: 24,
        glowOpacity: 0,
        backgroundColor: scheme.primary.withValues(alpha: 0.08),
      ),
      title: Container(
        width: 120,
        height: 12,
        color: scheme.primary.withValues(alpha: 0.08),
      ),
      subtitle: Container(
        width: 200,
        height: 10,
        color: scheme.primary.withValues(alpha: 0.08),
        margin: const EdgeInsets.only(top: 4),
      ),
    );
  }
}

/// 消息气泡骨架。
class ShimmerMessageBubble extends StatelessWidget {
  final bool isMe;

  const ShimmerMessageBubble({super.key, this.isMe = false});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Align(
        alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          width: 150 + (isMe ? 0 : 50),
          height: 40,
          decoration: BoxDecoration(
            color: scheme.primary.withValues(alpha: 0.08),
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(12),
              topRight: const Radius.circular(12),
              bottomLeft: isMe
                  ? const Radius.circular(12)
                  : const Radius.circular(2),
              bottomRight: isMe
                  ? const Radius.circular(2)
                  : const Radius.circular(12),
            ),
          ),
        ),
      ),
    );
  }
}

/// 好友申请骨架（头像 + 标题 + 副标题 + 右侧两个圆形按钮）。
class ShimmerFriendRequestTile extends StatelessWidget {
  const ShimmerFriendRequestTile({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return NebulaListTile(
      leading: NebulaAvatar(
        radius: 24,
        glowOpacity: 0,
        backgroundColor: scheme.primary.withValues(alpha: 0.08),
      ),
      title: Container(
        width: 140,
        height: 12,
        color: scheme.primary.withValues(alpha: 0.08),
      ),
      subtitle: Container(
        width: 220,
        height: 10,
        color: scheme.primary.withValues(alpha: 0.08),
        margin: const EdgeInsets.only(top: 4),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          NebulaAvatar(
            radius: 14,
            glowOpacity: 0,
            backgroundColor: scheme.primary.withValues(alpha: 0.08),
          ),
          const SizedBox(width: 8),
          NebulaAvatar(
            radius: 14,
            glowOpacity: 0,
            backgroundColor: scheme.primary.withValues(alpha: 0.08),
          ),
        ],
      ),
    );
  }
}

/// 群成员骨架（头像 + 标题）。
class ShimmerGroupMemberTile extends StatelessWidget {
  const ShimmerGroupMemberTile({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return NebulaListTile(
      leading: NebulaAvatar(
        radius: 24,
        glowOpacity: 0,
        backgroundColor: scheme.primary.withValues(alpha: 0.08),
      ),
      title: Container(
        width: 120,
        height: 12,
        color: scheme.primary.withValues(alpha: 0.08),
      ),
      subtitle: Container(
        width: 80,
        height: 10,
        color: scheme.primary.withValues(alpha: 0.08),
        margin: const EdgeInsets.only(top: 4),
      ),
    );
  }
}

/// 群信息骨架（头部大头像 + 标题 + N 行成员）。
class ShimmerGroupInfo extends StatelessWidget {
  final int memberCount;

  const ShimmerGroupInfo({super.key, this.memberCount = 6});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Shimmer.fromColors(
      baseColor: scheme.primary.withValues(alpha: 0.05),
      highlightColor: scheme.primary.withValues(alpha: 0.15),
      child: ListView(
        physics: const NeverScrollableScrollPhysics(),
        children: [
          // 头部
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                NebulaAvatar(
                  radius: 40,
                  glowOpacity: 0,
                  backgroundColor: scheme.primary.withValues(alpha: 0.08),
                ),
                const SizedBox(height: 12),
                Container(
                  width: 160,
                  height: 18,
                  color: scheme.primary.withValues(alpha: 0.08),
                ),
                const SizedBox(height: 4),
                Container(
                  width: 80,
                  height: 12,
                  color: scheme.primary.withValues(alpha: 0.08),
                ),
              ],
            ),
          ),
          const Divider(),
          for (int i = 0; i < memberCount; i++) const ShimmerGroupMemberTile(),
        ],
      ),
    );
  }
}

/// 搜索结果骨架（N 行 ListTile）。
class ShimmerSearchResults extends StatelessWidget {
  final int itemCount;

  const ShimmerSearchResults({super.key, this.itemCount = 8});

  @override
  Widget build(BuildContext context) {
    return ShimmerList(
      itemCount: itemCount,
      builder: (_) => const ShimmerFriendRequestTile(),
    );
  }
}
