import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_elevation.dart';
import '../../../core/theme/app_motion.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/constants/route_paths.dart';
import '../../../core/widgets/nebula_sheet.dart';
import '../../../core/widgets/network_banner.dart';
import '../../contact/providers/contact_notifier.dart';
import '../../contact/ui/contacts_drawer.dart';

/// 首页。
/// 使用 StatefulShellRoute.indexedStack 保持底部 Tab 状态。
/// 联系人通过 [Scaffold.drawer]（[ContactsDrawerPage]）访问，滑入/遮罩/
/// 返回键关闭由框架原生处理，上一页保留在抽屉背后可见。
class HomePage extends ConsumerStatefulWidget {
  final StatefulNavigationShell navigationShell;

  const HomePage({super.key, required this.navigationShell});

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  @override
  Widget build(BuildContext context) {
    // 未读好友申请红点
    final contact = ref.watch(contactNotifierProvider);
    final hasUnread = contact is ContactLoaded && contact.hasUnreadRequests;

    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      // 联系人抽屉：由 Scaffold.drawer 管理滑入/遮罩/返回，上一页保留在背后。
      drawer: const ContactsDrawerPage(),
      appBar: AppBar(
        leading: Container(
          // 有未读好友申请时给菜单图标主色光晕，提示有待处理（呼应未读胶囊）。
          decoration: hasUnread
              ? BoxDecoration(
                  shape: BoxShape.circle,
                  boxShadow: AppElevation.glow(
                    scheme.primary,
                    opacity: 0.45,
                    blur: 14,
                  ),
                )
              : null,
          child: Builder(
            builder: (drawerContext) => IconButton(
              icon: Badge(
                isLabelVisible: hasUnread,
                child: const Icon(Icons.menu),
              ),
              tooltip: '联系人',
              // 用 Builder 取 Scaffold 之下的 context，否则 Scaffold.of
              // 从 HomePage 自身 context（在 Scaffold 之上）查找会失败。
              onPressed: () => Scaffold.of(drawerContext).openDrawer(),
            ),
          ),
        ),
        actions: [
          _HomeCreateCta(onTap: _showCreateSheet),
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

/// 主 CTA「新建」按钮：极光渐变发光圆 + 按下 0.95 缩放 spring 回弹。
///
/// plan 微交互：FAB 按下 缩放 0.95 + 弹簧回弹。用 [GestureDetector]
/// 跟踪按下/抬起/取消 → [AnimatedScale] 在 _down=true 时 0.95，
/// 标准 M3 曲线（easeInOutCubicEmphasized）平滑过渡，抬起自动 spring 复位。
/// 私有于本页避免无谓外露。
class _HomeCreateCta extends StatefulWidget {
  final VoidCallback onTap;

  const _HomeCreateCta({required this.onTap});

  @override
  State<_HomeCreateCta> createState() => _HomeCreateCtaState();
}

class _HomeCreateCtaState extends State<_HomeCreateCta> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GestureDetector(
      onTapDown: (_) => setState(() => _down = true),
      onTapUp: (_) => setState(() => _down = false),
      onTapCancel: () => setState(() => _down = false),
      child: AnimatedScale(
        scale: _down ? 0.95 : 1.0,
        duration: AppMotion.fast,
        curve: AppMotion.standard,
        child: Container(
          width: 36,
          height: 36,
          alignment: Alignment.center,
          margin: const EdgeInsets.only(right: AppSpacing.sm),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: AppColors.auroraGradient,
            ),
            shape: BoxShape.circle,
            boxShadow: AppElevation.glow(
              AppColors.aurora,
              opacity: 0.4,
              blur: 14,
            ),
          ),
          child: IconButton(
            icon: Icon(Icons.add, color: scheme.onPrimary, size: 20),
            tooltip: '新建',
            onPressed: widget.onTap,
            padding: EdgeInsets.zero,
          ),
        ),
      ),
    );
  }
}
