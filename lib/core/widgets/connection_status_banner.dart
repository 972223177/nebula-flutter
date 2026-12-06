import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/constants/route_paths.dart';
import 'package:nebula_flutter/router/app_router.dart';
import 'package:nebula_flutter/core/services/grpc/connection_event.dart';
import 'package:nebula_flutter/core/services/grpc/connection_provider.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_isolate_event.dart';
import 'package:nebula_flutter/core/theme/app_motion.dart';
import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';

/// 连接状态方块内部状态枚举。
enum _PillState {
  idle,
  connecting,
  connected,
  disconnected,
  reconnecting,
  fatal,
  recovered,
  /// 鉴权失败（[FailedAuth]）：需用户操作，持久显示，不自动隐藏。
  authError,
}

/// 持久连接状态方块（Phase 27 D-01/D-02，重构为右上角极光药丸）。
///
/// 覆盖完整连接生命周期 + 鉴权失败态，挂在 `app_shell.dart` Stack 层。
/// 极光主题：seedDeep 背景 / aurora 强调 / onDeep@0.8 文字。
/// 位置：右上角，AppBar 下方（safeArea 顶部 + NebulaAppBar 默认 64 高 + 间距），
/// 淡入 + 从右侧滑入，比整条 banner 更隐晦。
///
/// 连接态数据源：`connectionEventProvider`（[ConnectionStateEvent]）；
/// 鉴权失败数据源：`connectionAuthEventProvider`（[ConnectionEvent.FailedAuth]）。
/// 原 [ConnectionGuardService] 弹出的重复 toast 已收敛到此方块，消除通知叠加。
class ConnectionStatusPill extends ConsumerStatefulWidget {
  const ConnectionStatusPill({super.key});

  @override
  ConsumerState<ConnectionStatusPill> createState() =>
      _ConnectionStatusPillState();
}

class _ConnectionStatusPillState extends ConsumerState<ConnectionStatusPill>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<Offset> _slide;
  late final Animation<double> _fade;
  _PillState _state = _PillState.idle;
  int _reconnectAttempt = 0;
  bool _wasDisconnected = false;
  Timer? _autoHideTimer;

  /// NebulaAppBar 默认 toolbar 高度（与 `NebulaAppBar.toolbarHeight` 一致）。
  /// 方块锚定在 AppBar 下方，故以此为偏移基准。
  static const double _appBarHeight = 64;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      duration: AppMotion.emphasized,
      vsync: this,
    );
    // 从右侧滑入
    _slide = Tween<Offset>(
      begin: const Offset(1.2, 0),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _controller, curve: AppMotion.decelerate));
    // 淡入
    _fade = Tween<double>(begin: 0, end: 1).animate(
      CurvedAnimation(parent: _controller, curve: AppMotion.standard),
    );

    // 订阅连接态 + 鉴权失败事件（见类注释）。
    // 放在 initState 而非 build，避免任何 build 期间 setState 边角问题，
    // 也让热重载更稳。回调均在 build 之后触发，setState 安全。
    ref.listenManual(connectionEventProvider, (_, next) {
      _handleEvent(next.value);
    });
    ref.listenManual(connectionAuthEventProvider, (_, next) {
      if (next.value is FailedAuth) {
        _safeTransitionTo(_PillState.authError);
      }
    });
  }

  @override
  void dispose() {
    _autoHideTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _transitionTo(_PillState newState) {
    if (_state == newState) return;
    _state = newState;
    if (newState == _PillState.idle) {
      _controller.reverse();
    } else {
      _controller.forward();
    }
    _autoHideTimer?.cancel();
    // 仅连接成功 / 恢复后自动隐藏；断开 / 重连 / 鉴权失败保持显示（需用户感知）。
    if (newState == _PillState.connected || newState == _PillState.recovered) {
      _autoHideTimer = Timer(const Duration(seconds: 2), () {
        _safeTransitionTo(_PillState.idle);
      });
    }
  }

  /// 安全的状态转换：mounted 守卫 + setState 触发 rebuild。
  ///
  /// 所有来自异步/外部来源（ref.listen 回调、Timer 回调）的状态变更都必须
  /// 走这个入口；_handleEvent 内部同步链路上仍可直接调 _transitionTo（已被
  /// 外层 setState 包裹）。
  void _safeTransitionTo(_PillState newState) {
    if (!mounted) return;
    setState(() {
      _transitionTo(newState);
    });
  }

  void _handleEvent(ConnectionStateEvent? event) {
    if (event == null) return;
    if (!mounted) return;
    setState(() {
      switch (event.type) {
      case ConnectionStateType.connecting:
        // 用户点「重新登录」后会发起新连接，从 authError 清回连接中。
        if (_state == _PillState.authError) {
          _transitionTo(_PillState.connecting);
          return;
        }
        if (_wasDisconnected) {
          _reconnectAttempt++;
          _transitionTo(_PillState.reconnecting);
        } else {
          _transitionTo(_PillState.connecting);
        }
      case ConnectionStateType.connected:
        if (_wasDisconnected) {
          _transitionTo(_PillState.recovered);
          _wasDisconnected = false;
          _reconnectAttempt = 0;
        } else {
          _transitionTo(_PillState.connected);
        }
      case ConnectionStateType.disconnected:
      case ConnectionStateType.error:
        _wasDisconnected = true;
        _transitionTo(_PillState.disconnected);
      case ConnectionStateType.fatal:
        // fatal 是终态：清状态，后续 connecting 视为首次连接。
        _wasDisconnected = false;
        _reconnectAttempt = 0;
        _transitionTo(_PillState.fatal);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    // 极光主题派生（aurora-page-scaffold 模式）
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final auroraColors = theme.extension<AuroraColors>();
    final isDark = theme.brightness == Brightness.dark;

    // 事件订阅已在 initState 通过 listenManual 完成（见 _handleEvent /
    // connectionAuthEventProvider），此处不再调用 ref.listen，避免在 build
    // 期间触发 setState。

    // 即使 idle 也保留 widget 树，让 SlideTransition 的 reverse() 动画可播。
    // idle 时 controller 已 reverse 到 0，offset=(1.2,0) 自动隐藏于屏外右侧。

    final (bg, accent, fg) = _colorsForState(
      isDark: isDark,
      auroraColors: auroraColors,
      scheme: scheme,
      background: theme.scaffoldBackgroundColor,
    );

    return Positioned(
      // safeArea 顶部 + NebulaAppBar 默认高 + 间距 → 锚定在 AppBar 下方右上角。
      top: MediaQuery.viewPaddingOf(context).top + _appBarHeight + 8,
      right: 12,
      child: FadeTransition(
        opacity: _fade,
        child: SlideTransition(
          position: _slide,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 280),
            child: Material(
              elevation: 6,
              borderRadius: BorderRadius.circular(AppSpacing.radiusXl),
              color: bg,
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _buildLeading(accent),
                    const SizedBox(width: 10),
                    Flexible(child: _buildMessage(fg)),
                    if (_state == _PillState.disconnected ||
                        _state == _PillState.fatal)
                      _buildRetryButton(fg)
                    else if (_state == _PillState.authError)
                      _buildReLoginButton(accent),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// 按状态派生三色（bg / accent / fg）。
  (Color, Color, Color) _colorsForState({
    required bool isDark,
    required AuroraColors? auroraColors,
    required ColorScheme scheme,
    required Color background,
  }) {
    final bg = switch (_state) {
      // 鉴权失败：亮色下用 errorContainer 染色突出「需操作」，暗色下仍走主场底色。
      _PillState.authError => isDark && auroraColors != null
          ? background.withValues(alpha: 0.95)
          : scheme.errorContainer,
      _ => isDark && auroraColors != null
          ? background.withValues(alpha: 0.95)
          : scheme.surface,
    };
    final fg = switch (_state) {
      _PillState.authError => isDark && auroraColors != null
          ? auroraColors.onDeep.withValues(alpha: 0.9)
          : scheme.onErrorContainer,
      _ => isDark && auroraColors != null
          ? auroraColors.onDeep.withValues(alpha: 0.8)
          : scheme.onSurface,
    };
    final accent = switch (_state) {
      _PillState.connecting || _PillState.reconnecting =>
        isDark && auroraColors != null
            ? auroraColors.aurora.withValues(alpha: 0.8)
            : scheme.tertiary,
      _PillState.connected || _PillState.recovered =>
        isDark && auroraColors != null ? auroraColors.aurora : scheme.primary,
      _PillState.disconnected ||
      _PillState.fatal ||
      _PillState.authError =>
        scheme.error,
      _PillState.idle => scheme.outline,
    };
    return (bg, accent, fg);
  }

  Widget _buildLeading(Color accent) {
    if (_state == _PillState.idle) {
      // idle 时 leading 不渲染任何图样（reverse 滑出动画期间避免图标闪烁）
      return const SizedBox.shrink();
    }
    if (_state == _PillState.connecting ||
        _state == _PillState.reconnecting) {
      return SizedBox(
        width: 18,
        height: 18,
        child: CircularProgressIndicator(strokeWidth: 2, color: accent),
      );
    }
    return Container(
      width: 30,
      height: 30,
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.16),
        shape: BoxShape.circle,
      ),
      child: Icon(
        _iconForState(),
        color: accent,
        size: 16,
      ),
    );
  }

  IconData _iconForState() => switch (_state) {
        _PillState.connected || _PillState.recovered => Icons.check_rounded,
        _PillState.disconnected => Icons.cloud_off_rounded,
        _PillState.fatal => Icons.error_outline_rounded,
        _PillState.authError => Icons.lock_outline_rounded,
        _ => Icons.info_outline_rounded,
      };

  Widget _buildMessage(Color fg) {
    final text = switch (_state) {
      _PillState.connecting => '连接中…',
      _PillState.connected => '已连接',
      _PillState.disconnected => '网络断开',
      _PillState.reconnecting => '重连中… (第 $_reconnectAttempt 次)',
      _PillState.fatal => '连接已停止',
      _PillState.recovered => '已恢复',
      _PillState.authError => '身份验证失败，请重新登录',
      _PillState.idle => '',
    };
    return Text(
      text,
      style: TextStyle(color: fg, fontSize: 14, fontWeight: FontWeight.w500),
    );
  }

  Widget _buildRetryButton(Color fg) {
    return TextButton(
      onPressed: () {
        ref
            .read(grpcConnectionProvider)
            .forceReconnect(reason: ReconnectReason.recovery);
      },
      child: Text('重试', style: TextStyle(color: fg, fontSize: 14)),
    );
  }

  Widget _buildReLoginButton(Color accent) {
    return TextButton(
      onPressed: () {
        // 跳登录页，重新登录后发起新连接（connecting 事件会清掉 authError 态）。
        ref.read(goRouterProvider).go(RoutePaths.login);
      },
      style: TextButton.styleFrom(foregroundColor: accent),
      child: const Text('重新登录', style: TextStyle(fontSize: 14)),
    );
  }
}
