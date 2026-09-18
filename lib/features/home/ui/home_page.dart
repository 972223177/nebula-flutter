import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:nebula_flutter/core/constants/route_paths.dart';
import 'package:nebula_flutter/core/widgets/app_badge.dart';
import 'package:nebula_flutter/core/widgets/nebula_app_bar.dart';
import 'package:nebula_flutter/core/widgets/nebula_navigation_bar.dart';
import 'package:nebula_flutter/core/widgets/nebula_primary_cta.dart';
import 'package:nebula_flutter/core/widgets/nebula_scaffold.dart';
import 'package:nebula_flutter/core/widgets/nebula_sheet.dart';
import 'package:nebula_flutter/core/widgets/network_banner.dart';
import 'package:nebula_flutter/router/root_back_handler.dart';
import 'package:nebula_flutter/features/ai_assistant/ui/widgets/ai_assistant_center_tab_button.dart';
import 'package:nebula_flutter/features/ai_assistant/ui/widgets/ai_assistant_clear_action.dart';
import 'package:nebula_flutter/features/ai_assistant/ui/widgets/ai_assistant_persona_action.dart';
import 'package:nebula_flutter/features/contact/providers/contact_notifier.dart';
import 'package:nebula_flutter/features/contact/ui/contacts_drawer.dart';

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
        // 13-03 修复落地：开启抽屉返回联动系统接管（抽屉打开后系统返回优先关抽屉）。
        // onDrawerChanged 仍先透传本地 [_drawerOpen] 同步（Scaffold 包装内先调用户回调）。
        syncFrameworkBackOnDrawer: true,
        // 联系人抽屉：由 Scaffold.drawer 管理滑入/遮罩/返回，上一页保留在背后。
        // 抽屉开合联动 [_drawerOpen]，使返回优先关闭抽屉而非触发退出守卫。
        onDrawerChanged: (open) => _drawerOpen.value = open,
        drawer: const ContactsDrawerPage(),
        appBar: _buildAppBar(),
        body: NetworkBanner(child: widget.navigationShell),
        bottomNavigationBar: NebulaNavigationBar(
          currentIndex: widget.navigationShell.currentIndex,
          onDestinationSelected: _onTabChanged,
          // 中间槽浮起圆钮（AI 助手）：品牌渐变 + 光晕 + 当前人格 emoji，
          // 单击切 tab、长按切角色；与两侧 pill tab 形成突出化对比。
          centerItem: AiAssistantCenterTabButton(
            selected: widget.navigationShell.currentIndex == 1,
            onTap: () => _onTabChanged(1),
          ),
          // 轻微上浮形成「浮起」层次；如需更强凸出（notch 效果）可调大，
          // 但需同步给列表底部加 inset 以免遮挡内容。
          centerLift: 6,
          destinations: const [
            // 暗色极光主场：tab 选中态用 aurora gradient pill + 主色 glow，
            // 与 chat_input_bar 发送按钮、_HomeCreateCta 视觉同源（NebulaTabPill）。
            // 64×32 圆角 16dp pill 包裹 20dp 白色 Icon，未选中态用 outline Icon。
            NavigationDestination(
              icon: Icon(Icons.chat_bubble_outline),
              selectedIcon: NebulaTabPill(icon: Icons.chat_bubble),
              label: '消息',
            ),
            // AI 助手（居中位）：聚光/星芒语义图标，与助手定位一致。
            // 注：突出化的「中心凸起」样式在后续批次落地，本批次先保证
            // 3 tab 结构与分支切换正确。
            NavigationDestination(
              icon: Icon(Icons.auto_awesome_outlined),
              selectedIcon: NebulaTabPill(icon: Icons.auto_awesome),
              label: 'AI 助手',
            ),
            NavigationDestination(
              icon: Icon(Icons.person_outline),
              selectedIcon: NebulaTabPill(icon: Icons.person),
              label: '我的',
            ),
          ],
        ),
      ),
    );
  }

  /// 返回链路统一埋点 tag。
  // static const _backLog = NebulaLogger('SystemBack');

  /// 系统返回（Android 返回键 / 侧滑手势）在根路由被 [PopScope] 接管后的回调。
  ///
  /// 抽屉展开时 [PopScope.canPop] 为 true，框架原生 pop 抽屉的
  /// [LocalHistoryEntry]（关抽屉）且不回调到此；子页 / 弹窗在独立 route 上亦由
  /// 框架先行关闭。仅当上述均无可关闭、真正回到根路由时 [didPop] 为 false 并触发
  /// 本回调，委托 [handleRootBack] 执行 loading 关闭 / 二次返回退出守卫。
  void _onSystemBack(bool didPop, Object? result) {
    // _backLog.info(
    //   'onSystemBack didPop=$didPop'
    //   ' canPop=${Navigator.of(context).canPop()}',
    // );
    if (didPop) return;
    final container = ProviderScope.containerOf(context, listen: false);
    handleRootBack(container);
  }

  void _onTabChanged(int index) {
    widget.navigationShell.goBranch(index);
  }

  /// 按当前分支定制 AppBar（单层 Scaffold 架构）。
  ///
  /// - **AI 助手分支（index 1）**：标题 + [AiAssistantClearAction]——原 AI 页
  ///   自带 `NebulaAppBar` 的 title/action 迁至此处（AI 页 shell 化为纯 body）；
  /// - **其余分支**：抽屉入口 + 新建 CTA（原行为，抽屉入口全 tab 可用）。
  NebulaAppBar _buildAppBar() {
    final isAiTab = widget.navigationShell.currentIndex == 1;
    return NebulaAppBar(
      // 菜单按钮 + 未读红点独立 ConsumerWidget，红点变化只重建按钮本身。
      leading: const _DrawerMenuButton(),
      title: isAiTab ? const Text('Nebula 助手') : null,
      actions: isAiTab
          ? const [AiAssistantPersonaAction(), AiAssistantClearAction()]
          : [NebulaPrimaryCta(onTap: _showCreateSheet)],
    );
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

    // plan PR2 ①：未读好友申请红点用 [AppBadge.dot] 替代 stock M3
    // `Badge(isLabelVisible: ...)`，统一「主品牌色贯穿」未读视觉语汇
    // （数字胶囊与红点均 primary + glow）。无未读时退化为裸 Icon，避免
    // 红点空挂。
    return IconButton(
      icon: hasUnread
          ? const AppBadge.dot(child: Icon(Icons.menu))
          : const Icon(Icons.menu),
      tooltip: '联系人',
      // 本按钮 context 已在 Scaffold 之下（AppBar.leading），可直接 Scaffold.of。
      onPressed: () => Scaffold.of(context).openDrawer(),
    );
  }
}


