import 'package:flutter/material.dart';
import 'package:shimmer/shimmer.dart';

/// Shimmer 骨架屏列表组件（Phase 4）。
///
/// 通用 loading 占位，用于 conversation/chat/contact 列表页。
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
