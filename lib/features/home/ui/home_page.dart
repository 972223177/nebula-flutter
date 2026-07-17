import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_elevation.dart';
import '../../../core/theme/app_motion.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/constants/route_paths.dart';
import '../../../core/widgets/nebula_scaffold.dart';
import '../../../core/widgets/nebula_sheet.dart';
import '../../../core/widgets/network_banner.dart';
import '../../../router/root_back_handler.dart';
import '../../contact/providers/contact_notifier.dart';
import '../../contact/ui/contacts_drawer.dart';
import '../../../core/utils/nebula_logger.dart';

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
  /// 抽屉是否展开，联动 [PopScope.canPop]：展开时返回优先关闭抽屉，
  /// 收起时返回才被根路由拦截执行退出守卫。
  ///
  /// 用 [ValueNotifier] + [ValueListenableBuilder] 局部驱动 [PopScope]，
  /// 抽屉开合仅重建 [PopScope] 而非整个 [HomePage]，避免全树重建。
  final ValueNotifier<bool> _drawerOpen = ValueNotifier<bool>(false);

  @override
  void dispose() {
    _drawerOpen.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 抽屉开合仅重建 PopScope（canPop），Scaffold 作为 child 缓存不参与重建。
    return ValueListenableBuilder<bool>(
      valueListenable: _drawerOpen,
      // PopScope 让框架在 Android 13+ predictive back 下接管返回：否则根路由
      // 「无内容可 pop」时框架会把返回交还系统直接 finish Activity。
      // 同一 route 上 [ModalRoute.popDisposition] 先查 PopEntry（本 PopScope）再查
      // willHandlePopInternally（抽屉的 [LocalHistoryEntry]），故 PopScope(canPop:false)
      // 会屏蔽「返回关抽屉」。因此 [canPop] 随抽屉开合联动：
      //  · 展开 → true → 框架原生 pop 抽屉 entry（关抽屉），不回调此处；
      //  · 收起 → false → 返回被 PopScope 拦截，didPop=false 回调此处执行退出守卫。
      // 子页 / 弹窗在独立 route 上，由框架先行关闭，不受影响。
      builder: (context, drawerOpen, child) => PopScope(
        canPop: drawerOpen,
        onPopInvokedWithResult: _onSystemBack,
        child: child!,
      ),
      child: NebulaScaffold(
        // 联系人抽屉：由 Scaffold.drawer 管理滑入/遮罩/返回，上一页保留在背后。
        // 抽屉开合联动 [_drawerOpen]，使返回优先关闭抽屉而非触发退出守卫。
        onDrawerChanged: (open) => _drawerOpen.value = open,
        drawer: const ContactsDrawerPage(),
        appBar: AppBar(
          // 菜单按钮 + 未读红点独立 ConsumerWidget，红点变化只重建按钮本身。
          leading: const _DrawerMenuButton(),
          actions: [_HomeCreateCta(onTap: _showCreateSheet)],
        ),
        body: NetworkBanner(child: widget.navigationShell),
        bottomNavigationBar: NavigationBar(
          selectedIndex: widget.navigationShell.currentIndex,
          onDestinationSelected: _onTabChanged,
          destinations: const [
            // 暗色极光主场：tab 选中态用 aurora gradient pill + 主色 glow，
            // 与 chat_input_bar 发送按钮、_HomeCreateCta 视觉同源。
            // 64×32 圆角 16dp pill 包裹 20dp 白色 Icon，未选中态用 outline Icon。
            NavigationDestination(
              icon: Icon(Icons.chat_bubble_outline),
              selectedIcon: _AuroraTabPill(icon: Icons.chat_bubble),
              label: '消息',
            ),
            NavigationDestination(
              icon: Icon(Icons.person_outline),
              selectedIcon: _AuroraTabPill(icon: Icons.person),
              label: '我的',
            ),
          ],
        ),
      ),
    );
  }

  /// 返回链路统一埋点 tag。
  static const _backLog = NebulaLogger('SystemBack');

  /// 系统返回（Android 返回键 / 侧滑手势）在根路由被 [PopScope] 接管后的回调。
  ///
  /// 抽屉展开时 [PopScope.canPop] 为 true，框架原生 pop 抽屉的
  /// [LocalHistoryEntry]（关抽屉）且不回调到此；子页 / 弹窗在独立 route 上亦由
  /// 框架先行关闭。仅当上述均无可关闭、真正回到根路由时 [didPop] 为 false 并触发
  /// 本回调，委托 [handleRootBack] 执行 loading 关闭 / 二次返回退出守卫。
  void _onSystemBack(bool didPop, Object? result) {
    _backLog.info(
      'onSystemBack didPop=$didPop'
      ' canPop=${Navigator.of(context).canPop()}',
    );
    if (didPop) return;
    final container = ProviderScope.containerOf(context, listen: false);
    handleRootBack(container);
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

/// 抽屉菜单按钮：点击打开联系人抽屉，未读好友申请时显示红点与主色光晕。
///
/// 独立 [ConsumerWidget] 监听 [contactNotifierProvider]，使未读红点变化
/// 只重建本按钮，而非触发整个 [HomePage] 重建。
class _DrawerMenuButton extends ConsumerWidget {
  const _DrawerMenuButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 未读好友申请红点
    final contact = ref.watch(contactNotifierProvider);
    final hasUnread = contact is ContactLoaded && contact.hasUnreadRequests;
    final scheme = Theme.of(context).colorScheme;

    return Container(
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
      child: IconButton(
        icon: Badge(isLabelVisible: hasUnread, child: const Icon(Icons.menu)),
        tooltip: '联系人',
        // 本按钮 context 已在 Scaffold 之下（AppBar.leading），可直接 Scaffold.of。
        onPressed: () => Scaffold.of(context).openDrawer(),
      ),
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

/// 暗色极光主场 tab 选中态 pill — aurora gradient + 主色 glow。
///
/// 64×32 圆角 16dp pill 包裹 20dp 白色 Icon，与 `_HomeCreateCta`
/// 和 `chat_input_bar` 发送按钮视觉同源，强化暗色极光视觉语汇。
///
/// 私有于 home_page，避免无谓外露。
class _AuroraTabPill extends StatelessWidget {
  final IconData icon;

  const _AuroraTabPill({required this.icon});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 64,
      height: 32,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: AppColors.auroraGradient,
        ),
        borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
        // 选中态光晕：与发送按钮同款 aurora glow，但 blur 略小（窄 pill 适配）。
        boxShadow: AppElevation.glow(AppColors.aurora, opacity: 0.4, blur: 12),
      ),
      // 白色 Icon 在 aurora 渐变（亮色三段）上对比度稳定（不像 onPrimary
      // 在暗色极光主题下是深紫）。
      child: Icon(icon, size: 20, color: Colors.white),
    );
  }
}
