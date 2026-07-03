import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../router/app_router.dart';

/// 边缘吸附 + 自动收起的可拖拽悬浮按钮。
///
/// 核心约束：
/// - 仅允许停在屏幕最左侧或最右侧边缘，Y 轴不越界，严禁屏幕中间停留
/// - expanded 态空闲 3s 后自动向边缘收起隐藏（仅露 8dp 宽矩形热点）
/// - 点击热点或拖拽热点 → 展开回 expanded 态
/// - 展开后点击 → 导航至 IPConfigPage（已在页内时不重复跳转）
///
/// 仅在非 kReleaseMode 下显示。
/// 收起态露出 8dp×40dp 矩形热点区域（vs 圆形方案仅一点），更易发现和点击。
class DraggableIpFab extends ConsumerStatefulWidget {
  const DraggableIpFab({super.key});

  @override
  ConsumerState<DraggableIpFab> createState() => _DraggableIpFabState();
}

enum _FabState { expanded, collapsed, dragging }

class _DraggableIpFabState extends ConsumerState<DraggableIpFab>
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

  // 导航互斥：已在 IPConfigPage 时阻止重复 push
  bool _navigating = false;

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
  ///
  /// value=0.0 → 完全隐藏（offset=hide），value=1.0 → 完全显示（offset=0）。
  /// forward(0→1)：滑入展开，reverse(1→0)：滑出收起。
  /// 拖拽时 direct set value=1.0，使 offset 归零，位置完全由手势控制。
  double get _collapseOffset {
    if (_animController.isCompleted) return 0;
    final hide =
        _onLeftEdge ? -(_fabWidth - _hotSpotWidth) : (_fabWidth - _hotSpotWidth);
    return hide * (1.0 - _animController.value);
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
          // 将 collapse offset 归零，让拖拽位置 = 实际视觉位置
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
          // 按钮已吸附到边缘，无需滑入动画，直接保持 visible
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
            _navigateToIpConfig();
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
              Icons.dns,
              size: 20,
              color: scheme.onPrimaryContainer,
            ),
          ),
        ),
      ),
    );
  }

  void _navigateToIpConfig() {
    if (_navigating) return; // 已在 IPConfigPage，不重复跳转
    _navigating = true;
    ref.read(goRouterProvider).pushNamed('ipConfig').then((_) {
      _navigating = false;
    });
  }
}
