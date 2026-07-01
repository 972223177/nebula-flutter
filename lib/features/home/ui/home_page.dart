import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/route_paths.dart';
import '../../../core/widgets/network_banner.dart';
import '../../contact/providers/contact_notifier.dart';
import '../../contact/ui/contacts_drawer.dart';

/// 首页。
/// 使用 StatefulShellRoute.indexedStack 保持底部 Tab 状态。
/// 联系人通过左侧 [ContactsDrawer] 抽屉访问。
class HomePage extends ConsumerStatefulWidget {
  final StatefulNavigationShell navigationShell;

  const HomePage({super.key, required this.navigationShell});

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  final _scaffoldKey = GlobalKey<ScaffoldState>();
  DateTime? _lastBackPress;

  @override
  Widget build(BuildContext context) {
    // 未读好友申请红点
    final contact = ref.watch(contactNotifierProvider);
    final hasUnread = contact is ContactLoaded && contact.hasUnreadRequests;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (!_scaffoldKey.currentState!.isDrawerOpen) {
          final now = DateTime.now();
          if (_lastBackPress == null ||
              now.difference(_lastBackPress!) > const Duration(seconds: 2)) {
            _lastBackPress = now;
            ScaffoldMessenger.of(context)
              ..hideCurrentSnackBar()
              ..showSnackBar(
                const SnackBar(
                  content: Text('再按一次退出应用'),
                  duration: Duration(seconds: 2),
                ),
              );
            return;
          }
          _lastBackPress = null;
        }
        context.pop();
      },
      child: Scaffold(
      key: _scaffoldKey,
      drawer: const ContactsDrawer(),
      appBar: AppBar(
        leading: IconButton(
          icon: hasUnread
              ? Badge(child: const Icon(Icons.menu))
              : const Icon(Icons.menu),
          tooltip: '联系人',
          onPressed: () => _scaffoldKey.currentState?.openDrawer(),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.add),
            tooltip: '新建',
            onPressed: _showCreateSheet,
          ),
        ],
      ),
      body: NetworkBanner(child: widget.navigationShell),
      bottomNavigationBar: NavigationBar(
        selectedIndex: widget.navigationShell.currentIndex,
        onDestinationSelected: _onTabChanged,
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.chat_bubble_outline),
            selectedIcon: Icon(Icons.chat_bubble),
            label: '消息',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person),
            label: '我的',
          ),
        ],
      ),
      ),
    );
  }

  void _onTabChanged(int index) {
    widget.navigationShell.goBranch(index);
  }

  void _showCreateSheet() {
    showModalBottomSheet<void>(
      context: context,
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // 拖拽手柄 (M3)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Container(
                width: 32,
                height: 4,
                decoration: BoxDecoration(
                  color: Theme.of(context)
                      .colorScheme
                      .onSurfaceVariant
                      .withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 4),
            // 标题
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  '新建',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ),
            const SizedBox(height: 4),
            ListTile(
              leading: Icon(
                Icons.group_add_outlined,
                color: Theme.of(context).colorScheme.primary,
              ),
              title: const Text('创建群聊'),
              subtitle: const Text('选择好友创建新的群组'),
              onTap: () {
                Navigator.of(context).pop();
                context.push(RoutePaths.createGroup);
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}
