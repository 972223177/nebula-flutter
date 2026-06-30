import 'package:flutter/material.dart';
import 'package:shimmer/shimmer.dart';

/// Shimmer 骨架屏列表组件（Phase 4）。
///
/// 通用 loading 占位，用于 conversation/chat/contact 列表页。
///
/// **使用原则**：
/// - 整页/大区域列表 loading 用骨架屏（用户体验更好，提前感知布局）
/// - 按钮内 / 小区域 / splash 用 `CircularProgressIndicator`（骨架屏反而突兀）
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
    return Shimmer.fromColors(
      baseColor: Theme.of(context).colorScheme.surfaceContainerHighest,
      highlightColor: Theme.of(context).colorScheme.surfaceContainerLow,
      child: ListView.builder(
        itemCount: itemCount,
        physics: const NeverScrollableScrollPhysics(),
        itemBuilder: (context, index) => builder(index),
      ),
    );
  }
}

/// 会话列表骨架 Card。
class ShimmerConversationTile extends StatelessWidget {
  const ShimmerConversationTile({super.key});

  @override
  Widget build(BuildContext context) {
    return const ListTile(
      leading: CircleAvatar(radius: 24),
      title: SizedBox(width: 120, height: 12),
      subtitle: SizedBox(width: 200, height: 10),
    );
  }
}

/// 消息气泡骨架。
class ShimmerMessageBubble extends StatelessWidget {
  final bool isMe;

  const ShimmerMessageBubble({super.key, this.isMe = false});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Align(
        alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          width: 150 + (isMe ? 0 : 50),
          height: 40,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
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
    return const ListTile(
      leading: CircleAvatar(radius: 24),
      title: SizedBox(width: 140, height: 12),
      subtitle: SizedBox(width: 220, height: 10),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircleAvatar(radius: 12),
          SizedBox(width: 8),
          CircleAvatar(radius: 12),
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
    return const ListTile(
      leading: CircleAvatar(radius: 24),
      title: SizedBox(width: 120, height: 12),
      subtitle: SizedBox(width: 80, height: 10),
    );
  }
}

/// 群信息骨架（顶部圆形大头像 + 标题 + 副标题 + N 行成员）。
///
/// 与 GroupInfoPage 真实布局一致：先头部，再成员列表。
class ShimmerGroupInfo extends StatelessWidget {
  final int memberCount;

  const ShimmerGroupInfo({super.key, this.memberCount = 6});

  @override
  Widget build(BuildContext context) {
    return Shimmer.fromColors(
      baseColor: Theme.of(context).colorScheme.surfaceContainerHighest,
      highlightColor: Theme.of(context).colorScheme.surfaceContainerLow,
      child: ListView(
        physics: const NeverScrollableScrollPhysics(),
        children: [
          // 头部：圆形大头像 + 名称 + 成员数
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: const [
                CircleAvatar(radius: 40),
                SizedBox(height: 12),
                SizedBox(width: 160, height: 18),
                SizedBox(height: 4),
                SizedBox(width: 80, height: 12),
              ],
            ),
          ),
          const Divider(),
          // 成员列表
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
