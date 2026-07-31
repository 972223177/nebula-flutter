import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:nebula_flutter/core/constants/route_paths.dart';
import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/app_text.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';
import 'package:nebula_flutter/core/widgets/nebula_avatar.dart';
import 'package:nebula_flutter/core/widgets/nebula_dialog.dart';
import 'package:nebula_flutter/core/widgets/nebula_scaffold.dart';
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart' show tokenManagerProvider;
import 'package:nebula_flutter/features/conversation/data/conversation_id_utils.dart'
    show ConversationIdUtils;
import 'package:nebula_flutter/features/contact/data/models/friend_model.dart';
import 'package:nebula_flutter/features/contact/providers/contact_notifier.dart';

/// 好友资料页 — 从好友列表点击进入（而非直接进入会话，断层 B 闭环）。
///
/// 展示好友头像/昵称/用户名，提供「发消息」「删除好友」两个操作。
/// 「删除好友」接驳既有 [ContactNotifier.deleteFriend]（此前为死能力），
/// 走 [NebulaDialog.confirmAsync] 统一 M3 弹窗（破坏性红色 + loading + 错误重试），
/// 删除成功后由 Drift Stream 自动从好友列表移除，本页 pop 回列表。
class FriendProfilePage extends ConsumerStatefulWidget {
  final int uid;
  final String? display;

  const FriendProfilePage({super.key, required this.uid, this.display});

  @override
  ConsumerState<FriendProfilePage> createState() => _FriendProfilePageState();
}

class _FriendProfilePageState extends ConsumerState<FriendProfilePage> {
  // 删除写库后 Drift Stream 会把好友移除，使 [FriendModel] 短暂变 null，
  // 本页若在 pop 前重渲染会回退到 'Unknown'。删除开始前缓存展示信息，
  // 即使 friend 变 null 也继续展示删除前的昵称/用户名，消除闪烁。
  String? _cachedName;
  String? _cachedUsername;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final auroraColors = theme.extension<AuroraColors>();
    final isDark = theme.brightness == Brightness.dark;
    // 头像全栈级派生：暗色下走 onDeep@0.16 + onDeep（leading 容器同源），
    // light 保持 M3 规范 primaryContainer / onPrimaryContainer。
    final avatarBg = isDark && auroraColors != null
        ? auroraColors.onDeep.withValues(alpha: 0.16)
        : scheme.primaryContainer;
    final avatarFg = isDark && auroraColors != null
        ? auroraColors.onDeep
        : scheme.onPrimaryContainer;
    // chat_outlined icon CTA 全栈级派生：暗色下走 auroraColors.aurora
    // （与 friend_request 接受 icon / character_picker 选中 / add_friend 等待验证
    // 同源），light 保持 M3 规范 primary。
    final chatIconColor = isDark && auroraColors != null
        ? auroraColors.aurora
        : scheme.primary;
    final contact = ref.watch(contactNotifierProvider);

    FriendModel? friend;
    if (contact is ContactLoaded) {
      for (final f in contact.friends) {
        if (f.uid == widget.uid) {
          friend = f;
          break;
        }
      }
    }
    // friend 存在优先用实时值；被移除后回退到删除前缓存，最后才降级 'Unknown'。
    final name = friend?.display ?? _cachedName ?? widget.display ?? 'Unknown';
    final username = friend?.username ?? _cachedUsername;

    return NebulaScaffold(
      appBar: AppBar(title: const Text('好友资料')),
      body: ListView(
        children: [
          const SizedBox(height: 40),
          Center(
            child: Column(
              children: [
                NebulaAvatar(
                  key: const Key('friend_avatar'),
                  radius: 44,
                  glowOpacity: 0.35,
                  glowBlur: 22,
                  glowSpread: 0,
                  initials: _avatarLetter(name),
                  backgroundColor: avatarBg,
                  textStyle: theme.textTheme.headlineMedium?.copyWith(
                    color: avatarFg,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  key: const Key('friend_name'),
                  name,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (username != null && username.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    key: const Key('friend_username'),
                    '@$username',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 32),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
            child: Card(
              child: Column(
                children: [
                  ListTile(
                    leading: Icon(Icons.chat_outlined, color: chatIconColor),
                    title: const Text('发消息'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _openChat(context, name),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: Icon(
                      Icons.person_remove_outlined,
                      color: scheme.error,
                    ),
                    title: Text('删除好友', style: AppText.error(scheme)),
                    onTap: () => _confirmDelete(context),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _openChat(BuildContext context, String name) {
    final myId = ref.read(tokenManagerProvider).getCurrentUserId();
    if (myId == null) return;
    final convId = ConversationIdUtils.buildPrivateConversationId(
      myId,
      widget.uid,
    );
    context.push('${RoutePaths.conversations}/$convId');
  }

  Future<void> _confirmDelete(BuildContext context) async {
    // 删除前缓存当前好友展示信息，避免 Stream 推空后本页闪烁到 'Unknown'。
    final contact = ref.read(contactNotifierProvider);
    FriendModel? current;
    if (contact is ContactLoaded) {
      for (final f in contact.friends) {
        if (f.uid == widget.uid) {
          current = f;
          break;
        }
      }
    }
    _cachedName = current?.display ?? widget.display;
    _cachedUsername = current?.username;

    final ok = await NebulaDialog.confirmAsync(
      context,
      title: '删除好友',
      message: '确定要删除该好友吗？删除后聊天记录也会一并清除。',
      confirmText: '删除',
      confirmStyle: NebulaDialogStyle.destructive,
      loadingMessage: '正在删除...',
      onConfirm: () async {
        await ref
            .read(contactNotifierProvider.notifier)
            .deleteFriend(widget.uid);
        return true;
      },
    );
    // 删除成功（onConfirm 已返回 true）后立即 pop，不等待外层额外判断，
    // 缩短本页在 Stream 推空后的可见窗口。
    if (ok && context.mounted) context.pop();
  }

  static String _avatarLetter(String name) {
    if (name.isEmpty || name == 'Unknown') return '?';
    return name[0].toUpperCase();
  }
}
