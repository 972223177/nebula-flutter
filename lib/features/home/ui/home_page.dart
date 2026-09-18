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
          // 槽位映射：shell 分支 0(消息) → 槽 0；分支 1(我的) → 槽 2。
          // 槽 1 是 AI 助手入口（非 shell 分支，未选中态）。
          currentIndex: _navSlotForBranch(widget.navigationShell.currentIndex),
          onDestinationSelected: _onDestinationSelected,
          // 中间槽浮起圆钮（AI 助手入口）：品牌渐变 + 光晕 + 当前人格 emoji。
          // 单击 push 二级页面、长按切角色（见 AiAssistantCenterTabButton）。
          centerItem: AiAssistantCenterTabButton(onTap: _openAiAssistant),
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
            // AI 助手入口槽：icon 由 centerItem（浮起圆钮）承担，本槽仅占位
            // 保等宽 + 保留 label（见 NebulaNavigationBar.centerItem 契约）。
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

  /// shell 分支索引 → 底部槽位索引（槽 1 为 AI 助手入口，不参与分支映射）。
  static int _navSlotForBranch(int branchIndex) => branchIndex == 1 ? 2 : 0;

  /// 底部槽位点击 → 分支切换；中心槽（1）是二级页面入口，不切分支。
  void _onDestinationSelected(int navSlot) {
    if (navSlot == 1) {
      _openAiAssistant();
      return;
    }
    widget.navigationShell.goBranch(navSlot == 0 ? 0 : 1);
  }

  /// 打开 AI 助手二级页面（push 全屏，遮盖底部导航）。
  ///
  /// 二级页面形态（2026-09-18 决策）：AI 助手依赖 LLM 设置（runtime /
  /// provider / 模型），每次进入重建页面即可拿到最新设置与全新订阅；
  /// 设置变更的"实时感知"仍由 provider 依赖图承担（如
  /// `activeLlmRuntimeProvider` listen → 重建 AgentHub），与导航形态无关。
  /// 底部中间入口保留一键直达与长按切角色。
  void _openAiAssistant() {
    // 防重入：导航栏仅在二级页面关闭时可见，但同帧内连点可能重复 push。
    if (GoRouterState.of(context).matchedLocation == RoutePaths.aiAssistant) {
      return;
    }
    context.push(RoutePaths.aiAssistant);
  }

  /// 顶部 AppBar（单一形态）：抽屉入口 + 新建 CTA。
  ///
  /// AI 助手为二级页面（自带 `NebulaAppBar`，见 ai_assistant_page），
  /// 不再由本页按分支定制。
  NebulaAppBar _buildAppBar() {
    return NebulaAppBar(
      // 菜单按钮 + 未读红点独立 ConsumerWidget，红点变化只重建按钮本身。
      leading: const _DrawerMenuButton(),
      actions: [NebulaPrimaryCta(onTap: _showCreateSheet)],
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


