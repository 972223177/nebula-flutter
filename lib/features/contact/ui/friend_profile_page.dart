import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/route_paths.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/nebula_dialog.dart';
import '../../auth/providers/auth_provider.dart' show tokenManagerProvider;
import '../../conversation/data/conversation_id_utils.dart'
    show ConversationIdUtils;
import '../data/models/friend_model.dart';
import '../providers/contact_notifier.dart';

/// 好友资料页 — 从好友列表点击进入（而非直接进入会话，断层 B 闭环）。
///
/// 展示好友头像/昵称/用户名，提供「发消息」「删除好友」两个操作。
/// 「删除好友」接驳既有 [ContactNotifier.deleteFriend]（此前为死能力），
/// 走 [NebulaDialog.confirmAsync] 统一 M3 弹窗（破坏性红色 + loading + 错误重试），
/// 删除成功后由 Drift Stream 自动从好友列表移除，本页 pop 回列表。
class FriendProfilePage extends ConsumerWidget {
  final int uid;
  final String? display;

  const FriendProfilePage({
    super.key,
    required this.uid,
    this.display,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final contact = ref.watch(contactNotifierProvider);

    FriendModel? friend;
    if (contact is ContactLoaded) {
      for (final f in contact.friends) {
        if (f.uid == uid) {
          friend = f;
          break;
        }
      }
    }
    final name = friend?.display ?? display ?? 'Unknown';
    final username = friend?.username;

    return Scaffold(
      appBar: AppBar(title: const Text('好友资料')),
      body: ListView(
        children: [
          const SizedBox(height: 40),
          Center(
            child: Column(
              children: [
                CircleAvatar(
                  radius: 44,
                  backgroundColor: scheme.primaryContainer,
                  child: Text(
                    _avatarLetter(name),
                    style: theme.textTheme.headlineMedium?.copyWith(
                      color: scheme.onPrimaryContainer,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  name,
                  style: theme.textTheme.titleLarge
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
                if (username != null && username.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    '@$username',
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(color: scheme.onSurfaceVariant),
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
                    leading: Icon(Icons.chat_outlined, color: scheme.primary),
                    title: const Text('发消息'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _openChat(context, ref, name),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: Icon(Icons.person_remove_outlined,
                        color: scheme.error),
                    title: Text('删除好友',
                        style: TextStyle(color: scheme.error)),
                    onTap: () => _confirmDelete(context, ref),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _openChat(BuildContext context, WidgetRef ref, String name) {
    final myId = ref.read(tokenManagerProvider).getCurrentUserId();
    if (myId == null) return;
    final convId = ConversationIdUtils.buildPrivateConversationId(myId, uid);
    context.push('${RoutePaths.conversations}/$convId', extra: name);
  }

  Future<void> _confirmDelete(BuildContext context, WidgetRef ref) async {
    final ok = await NebulaDialog.confirmAsync(
      context,
      title: '删除好友',
      message: '确定要删除该好友吗？删除后聊天记录也会一并清除。',
      confirmText: '删除',
      confirmStyle: NebulaDialogStyle.destructive,
      loadingMessage: '正在删除...',
      onConfirm: () async {
        await ref.read(contactNotifierProvider.notifier).deleteFriend(uid);
        return true;
      },
    );
    if (ok && context.mounted) context.pop();
  }

  static String _avatarLetter(String name) {
    if (name.isEmpty || name == 'Unknown') return '?';
    return name[0].toUpperCase();
  }
}
