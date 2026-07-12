import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/route_paths.dart';
import '../../../core/widgets/nebula_sheet.dart';
import '../../../core/widgets/network_banner.dart';
import '../../../core/widgets/top_notification.dart';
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
        // 若有上层路由（如 ChatPage），PopScope 的 canPop: false 可能错误拦截了
        // 针对上层路由的 pop 事件，此时应委托 GoRouter 执行真正的 pop
        final goRouter = GoRouter.of(context);
        if (goRouter.canPop()) {
          goRouter.pop();
          return;
        }
        // 已是栈底，执行双击退出逻辑
        if (!_scaffoldKey.currentState!.isDrawerOpen) {
          final now = DateTime.now();
          if (_lastBackPress == null ||
              now.difference(_lastBackPress!) > const Duration(seconds: 2)) {
            _lastBackPress = now;
            TopNotification.showInfo('再按一次退出应用');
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
          icon: Badge(
            isLabelVisible: hasUnread,
            child: const Icon(Icons.menu),
          ),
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
    NebulaSheet.menu(
      context,
      title: '新建',
      items: [
        NebulaMenuItem(
          icon: Icons.group_add_outlined,
          title: '创建群聊',
          subtitle: '选择好友创建新的群组',
          onTap: () => context.push(RoutePaths.createGroup),
        ),
      ],
    );
  }
}
