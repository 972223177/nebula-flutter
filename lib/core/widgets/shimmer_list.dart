import 'package:flutter/material.dart';

import 'package:nebula_flutter/core/widgets/nebula_avatar.dart';
import 'package:nebula_flutter/core/widgets/nebula_list_tile.dart';
import 'package:nebula_flutter/core/theme/theme_profile.dart';

/// 骨架屏列表组件。
///
/// 通用 loading 占位，用于 conversation/chat/contact 列表页。
///
/// **使用原则**：
/// - 整页/大区域列表 loading 用骨架屏（用户体验更好，提前感知布局）
/// - 按钮内 / 小区域 / splash 用 `CircularProgressIndicator`（骨架屏反而突兀）
///
/// **静态骨架（2026-09-01 起）**：
/// - 原基于 `shimmer` 包的全屏动画（`Shimmer.fromColors`）每帧 SaveLayer +
///   `alwaysNeedsCompositing` 强制全屏离屏合成，是「所有异步页面跳转/加载
///   卡顿」的共性根因之一（真机实测确认）；
/// - 现为**静态色块骨架**（零动画、零每帧开销），色块统一走
///   `scheme.primary @ 8%` 极光派生（替代 M3 stock 灰底）。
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
    // 静态骨架：不引入 shimmer 动画层（每帧 SaveLayer + 强制合成），
    // 消除异步页面骨架期卡顿（2026-09-01 真机验证）。
    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 4),
      itemCount: itemCount,
      physics: const NeverScrollableScrollPhysics(),
      itemBuilder: (context, index) => builder(index),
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
              topLeft: Radius.circular(context.shapeTokens.md),
              topRight: Radius.circular(context.shapeTokens.md),
              bottomLeft: isMe
                  ? Radius.circular(context.shapeTokens.md)
                  : Radius.circular(context.shapeTokens.xxs),
              bottomRight: isMe
                  ? Radius.circular(context.shapeTokens.xxs)
                  : Radius.circular(context.shapeTokens.md),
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
    // 静态骨架：不引入 shimmer 动画层（每帧 SaveLayer + 强制合成），
    // 消除异步页面骨架期卡顿（2026-09-01 真机验证）。
    final scheme = Theme.of(context).colorScheme;
    return ListView(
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
