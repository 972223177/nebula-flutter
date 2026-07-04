import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../router/app_router.dart';
import 'top_notification.dart';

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
    _animController.addListener(() => setState(() {}));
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

  // ── 吸附到边缘 ──
  void _snapToEdge(double dragEndX) {
    final snapLeft = dragEndX < _screen.width / 2;
    _onLeftEdge = snapLeft;
    _left = snapLeft ? 0 : _screen.width - _fabWidth;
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

  // ── 弹出调试菜单 ──
  void _showDebugMenu() {
    final router = ref.read(goRouterProvider);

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
        router.pushNamed(routeName);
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
        final size = MediaQuery.of(context).size;
        if (mounted && _screen != size) {
          setState(() {
            _screen = size;
            _left = 0; // 初始左侧
            _top = size.height * 0.3;
          });
        }
      });
      return const SizedBox(width: _fabWidth, height: _fabHeight);
    }

    final scheme = Theme.of(context).colorScheme;
    final isCollapsed = _state == _FabState.collapsed;
    final opacity = switch (_state) {
      _FabState.expanded => 0.85,
      _FabState.collapsed => 0.5,
      _FabState.dragging => 0.9,
    };

    return Positioned(
      left: _left + _collapseOffset,
      top: _top,
      child: GestureDetector(
        // ── 拖拽 ──
        onPanStart: (_) {
          _animController.value = 1.0;
          setState(() => _state = _FabState.dragging);
        },
        onPanUpdate: (details) {
          setState(() {
            _left = (_left + details.delta.dx)
                .clamp(0.0, _screen.width - _fabWidth);
            _top = (_top + details.delta.dy)
                .clamp(0.0, _screen.height - _fabHeight);
          });
        },
        onPanEnd: (details) {
          _snapToEdge(_left + _fabWidth / 2);
          _animController.value = 1.0;
        },

        // ── 点击 ──
        onTap: () {
          if (isCollapsed) {
            // collapsed → expanded
            setState(() => _state = _FabState.expanded);
            _animController.forward(from: 0);
            _resetIdleTimer();
          } else {
            _showDebugMenu();
          }
        },

        child: Opacity(
          opacity: opacity,
          child: Container(
            width: _fabWidth,
            height: _fabHeight,
            decoration: BoxDecoration(
              color: scheme.primaryContainer,
              borderRadius: BorderRadius.circular(_cornerRadius),
              boxShadow: [
                BoxShadow(
                  color: scheme.shadow.withValues(alpha: 0.3),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Icon(
              Icons.bug_report,
              size: 20,
              color: scheme.onPrimaryContainer,
            ),
          ),
        ),
      ),
    );
  }
}
