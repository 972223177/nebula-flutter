import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:go_router/go_router.dart';

import 'package:nebula_flutter/router/app_router.dart';
import 'package:nebula_flutter/core/theme/theme_profile.dart';
import 'package:nebula_flutter/core/widgets/top_notification.dart';

// ──────────────────────────────────────────────
// 调试菜单入口模型（扩展时仅需追加条目）
// ──────────────────────────────────────────────

/// 调试菜单条目定义。
///
/// 新增调试页面入口时，在 [DebugToolFab._kDebugMenuEntries] 中追加一条即可，
/// 无需修改菜单弹出逻辑。
class _DebugMenuEntry {
  final String label;
  final IconData icon;
  final String routeName;

  const _DebugMenuEntry({
    required this.label,
    required this.icon,
    required this.routeName,
  });
}

// ──────────────────────────────────────────────
// DebugToolFab
// ──────────────────────────────────────────────

/// 可拖拽调试工具悬浮按钮。
///
/// 核心约束：
/// - 仅允许停在屏幕最左侧或最右侧边缘，Y 轴不越界，严禁屏幕中间停留
/// - expanded 态空闲 3s 后自动向边缘收起隐藏（仅露 8dp 宽矩形热点）
/// - 点击热点或拖拽热点 → 展开回 expanded 态
/// - 展开后点击 → 弹出调试菜单（日志 / 切换 host / ...）
///
/// 仅在非 kReleaseMode 下显示。
class DebugToolFab extends ConsumerStatefulWidget {
  const DebugToolFab({super.key});

  @override
  ConsumerState<DebugToolFab> createState() => _DebugToolFabState();
}

enum _FabState { expanded, collapsed, dragging }

class _DebugToolFabState extends ConsumerState<DebugToolFab>
    with SingleTickerProviderStateMixin {
  static const _fabWidth = 48.0;
  static const _fabHeight = 40.0;
  static const _cornerRadius = 12.0;
  static const _hotSpotWidth = 8.0;
  static const _touchPad = 6.0;
  static const _idleDuration = Duration(seconds: 3);

  late AnimationController _animController;
  _FabState _state = _FabState.expanded;

  // 位置（锚点是 FAB 左上角）
  double _left = 0;
  double _top = 200;

  // 边缘侧：true = 左侧，false = 右侧
  bool _onLeftEdge = true;

  // 屏幕尺寸
  Size _screen = Size.zero;

  // 空闲计时器
  Timer? _idleTimer;

  // ── 静态菜单列表 ──
  static const List<_DebugMenuEntry> _kDebugMenuEntries = [
    _DebugMenuEntry(
      label: '日志',
      icon: Icons.article_outlined,
      routeName: 'logViewer',
    ),
    _DebugMenuEntry(
      label: '连接状态',
      icon: Icons.sensors,
      routeName: 'connectionDebug',
    ),
    _DebugMenuEntry(
      label: '切换 host',
      icon: Icons.dns,
      routeName: 'ipConfig',
    ),
  ];

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      duration: const Duration(milliseconds: 300),
      vsync: this,
    );
    _resetIdleTimer();
  }

  @override
  void dispose() {
    _idleTimer?.cancel();
    _animController.dispose();
    super.dispose();
  }

  void _resetIdleTimer() {
    _idleTimer?.cancel();
    if (_state == _FabState.expanded) {
      _idleTimer = Timer(_idleDuration, _onIdle);
    }
  }

  void _onIdle() {
    if (_state != _FabState.expanded) return;
    setState(() => _state = _FabState.collapsed);
    _animController.reverse();
  }

  // ── 吸附到边缘（_touchPad 使视觉对齐屏幕边缘）──
  void _snapToEdge(double dragEndX) {
    final snapLeft = dragEndX < _screen.width / 2;
    _onLeftEdge = snapLeft;
    _left = snapLeft
        ? -_touchPad
        : _screen.width - _fabWidth - _touchPad;
    _top = _top.clamp(0.0, _screen.height - _fabHeight);
    setState(() => _state = _FabState.expanded);
    _resetIdleTimer();
  }

  // ── 展开/收起 X 偏移 ──
  double get _collapseOffset {
    if (_animController.isCompleted) return 0;
    final hide =
        _onLeftEdge ? -(_fabWidth - _hotSpotWidth) : (_fabWidth - _hotSpotWidth);
    return hide * (1.0 - _animController.value);
  }

  // ── 调试页面导航（singleTask 模式） ──
  ///
  /// - 未入栈 → push
  /// - 已在栈顶 → 忽略
  /// - 在栈中但非顶 → pop 回该页
  void _navigateToDebugPage(String routeName) {
    final router = ref.read(goRouterProvider);
    final matches = router.routerDelegate.currentConfiguration.matches;

    // 找到目标在栈中的位置（最后出现处）
    int? targetIndex;
    for (int i = matches.length - 1; i >= 0; i--) {
      final route = matches[i].route;
      if (route is GoRoute && route.name == routeName) {
        targetIndex = i;
        break;
      }
    }

    if (targetIndex == null) {
      // 未入栈 → push
      router.pushNamed(routeName);
    } else if (targetIndex == matches.length - 1) {
      // 已在栈顶 → 忽略
      return;
    } else {
      // 在栈中但非顶 → pop 回该页
      for (int i = 0; i < matches.length - targetIndex - 1; i++) {
        router.pop();
      }
    }
  }

  // ── 弹出调试菜单 ──
  void _showDebugMenu() {
    // 获取 FAB 在全局坐标系中的位置，作为 showMenu 的锚点
    final RenderBox? fabBox = context.findRenderObject() as RenderBox?;
    if (fabBox == null) return;
    final Offset fabOffset = fabBox.localToGlobal(Offset.zero);
    final Size fabSize = fabBox.size;
    final Rect fabRect = fabOffset & fabSize;

    // DebugToolFab 位于 MaterialApp.router 的 builder 回调中，
    // 其 context 不在 Navigator 子树内，需通过全局 navigatorKey 获取
    // Navigator 内的 context，否则 showMenu 会报 "does not include a Navigator"
    final navContext = ref.read(globalNavigatorKeyProvider).currentContext;
    if (navContext == null) return;

    const menuGap = 8.0;

    // 计算锚点：FAB 在左侧则菜单在右侧，FAB 在右侧则菜单在左侧
    final Rect anchorRect;
    if (_onLeftEdge) {
      anchorRect = Rect.fromLTWH(
        fabRect.right + menuGap,
        fabRect.top,
        1,
        fabRect.height,
      );
    } else {
      anchorRect = Rect.fromLTWH(
        fabRect.left - menuGap - 1,
        fabRect.top,
        1,
        fabRect.height,
      );
    }

    final position = RelativeRect.fromRect(
      anchorRect,
      Offset.zero & _screen,
    );

    showMenu<String>(
      context: navContext,
      position: position,
      items: _kDebugMenuEntries.map((entry) {
        return PopupMenuItem<String>(
          value: entry.routeName,
          child: Row(
            children: [
              Icon(entry.icon, size: 20),
              const SizedBox(width: 12),
              Text(entry.label),
            ],
          ),
        );
      }).toList(),
    ).then((routeName) {
      if (routeName != null) {
        _navigateToDebugPage(routeName);
      }
      _resetIdleTimer();
    });
  }

  @override
  Widget build(BuildContext context) {
    // 仅在非 Release 模式下显示
    if (kReleaseMode) return const SizedBox.shrink();

    // 首次获取屏幕尺寸
    if (_screen == Size.zero) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final media = MediaQuery.of(context);
        final size = media.size;
        final padding = media.padding;
        if (mounted && _screen != size) {
          setState(() {
            _screen = size;
            _left = -_touchPad; // 初始左侧（_touchPad 使视觉对齐屏幕边缘）
            // 初始停在安全区内的 30% 高度处，避让状态栏/手势条
            _top = padding.top +
                (size.height - padding.top - padding.bottom) * 0.3;
          });
        }
      });
      return const SizedBox(width: _fabWidth, height: _fabHeight);
    }

    final scheme = Theme.of(context).colorScheme;
    // 安全区内边距，用于约束拖拽 Y 轴范围，避让状态栏与底部手势条
    final padding = MediaQuery.of(context).padding;
    final opacity = switch (_state) {
      _FabState.expanded => 0.85,
      _FabState.collapsed => 0.5,
      _FabState.dragging => 0.9,
    };

    // 动画仅驱动 left 偏移（_collapseOffset），其余子树（手势/图标）帧间稳定；
    // 用 AnimatedBuilder 收敛逐帧重建，避免 addListener+setState 整组件重建。
    return AnimatedBuilder(
      animation: _animController,
      builder: (_, child) => Positioned(
        left: _left + _collapseOffset,
        top: _top,
        child: child!,
      ),
      child: GestureDetector(
        // ── 拖拽 ──
        onPanStart: (_) {
          _animController.value = 1.0;
          setState(() => _state = _FabState.dragging);
        },
        onPanUpdate: (details) {
          setState(() {
            _left = (_left + details.delta.dx)
                .clamp(-_touchPad, _screen.width - _fabWidth - _touchPad);
            _top = (_top + details.delta.dy).clamp(
              padding.top,
              _screen.height - _fabHeight - padding.bottom,
            );
          });
        },
        onPanEnd: (details) {
          _snapToEdge(_left + _fabWidth / 2);
          _animController.value = 1.0;
        },

        // ── 点击 ──
        onTap: () {
          // 仅完全展开（动画完毕 + expanded 态）才弹出菜单
          if (_state == _FabState.expanded && _animController.isCompleted) {
            _showDebugMenu();
          } else {
            // collapsed 或正在动画中 → 展开到 expanded
            setState(() => _state = _FabState.expanded);
            _animController.forward(from: 0);
            _resetIdleTimer();
          }
        },

        child: Opacity(
          opacity: opacity,
          child: SizedBox(
            width: _fabWidth + _touchPad * 2,
            height: _fabHeight + _touchPad * 2,
            child: Center(
              child: Container(
                width: _fabWidth,
                height: _fabHeight,
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  borderRadius: BorderRadius.circular(_cornerRadius),
                  boxShadow: context.elevationTokens.glow(
                    scheme.primary,
                    opacity: 0.3,
                    blur: 16,
                    spread: -2,
                    offset: const Offset(0, 4),
                  ),
                ),
                child: Icon(
                  Icons.bug_report,
                  size: 20,
                  color: scheme.onPrimaryContainer,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
