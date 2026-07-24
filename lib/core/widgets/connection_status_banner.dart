import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/grpc/connection_provider.dart';
import '../services/grpc/grpc_isolate_event.dart';
import '../theme/app_spacing.dart';
import '../theme/aurora_colors.dart';

/// 连接状态 banner 内部状态枚举。
enum _BannerState {
  idle,
  connecting,
  connected,
  disconnected,
  reconnecting,
  fatal,
  recovered,
}

/// 持久连接状态 banner（Phase 27 D-01/D-02）。
///
/// 覆盖完整连接生命周期 6 状态，挂在 `app_shell.dart` Stack 层。
/// 极光主题：seedDeep 背景 / aurora 强调 / onDeep@0.8 文字 / 弹性滑入动画。
/// 不替代 TopNotification（banner 专注连接状态，TopNotification 用于瞬时操作提示）。
///
/// 数据源：`connectionEventProvider`（StreamProvider<ConnectionStateEvent>）+
/// `connectionNotifierProvider`（bool）。
class ConnectionStatusBanner extends ConsumerStatefulWidget {
  const ConnectionStatusBanner({super.key});

  @override
  ConsumerState<ConnectionStatusBanner> createState() =>
      _ConnectionStatusBannerState();
}

class _ConnectionStatusBannerState extends ConsumerState<ConnectionStatusBanner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<Offset> _slide;
  _BannerState _state = _BannerState.idle;
  int _reconnectAttempt = 0;
  bool _wasDisconnected = false;
  Timer? _autoHideTimer;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      duration: const Duration(milliseconds: 420),
      vsync: this,
    );
    _slide = Tween<Offset>(
      begin: const Offset(0, -1.2),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.elasticOut));
  }

  @override
  void dispose() {
    _autoHideTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _transitionTo(_BannerState newState) {
    if (_state == newState) return;
    _state = newState;
    if (newState == _BannerState.idle) {
      _controller.reverse();
    } else {
      _controller.forward();
    }
    _autoHideTimer?.cancel();
    if (newState == _BannerState.connected ||
        newState == _BannerState.recovered) {
      _autoHideTimer = Timer(const Duration(seconds: 2), () {
        // 同 ref.listen 的 rebuild 问题：Timer 回调改 _state 不触发 build，
        // 必须 setState 包一层。`mounted` 守卫防 dispose 后。
        _safeTransitionTo(_BannerState.idle);
      });
    }
  }

  /// 安全的状态转换：mounted 守卫 + setState 触发 rebuild。
  ///
  /// 所有来自异步/外部来源（ref.listen 回调、Timer 回调）的状态变更都必须
  /// 走这个入口；_handleEvent 内部同步链路上仍可直接调 _transitionTo（已被
  /// 外层 setState 包裹）。
  void _safeTransitionTo(_BannerState newState) {
    if (!mounted) return;
    setState(() {
      _transitionTo(newState);
    });
  }

  void _handleEvent(ConnectionStateEvent? event) {
    if (event == null) return;
    switch (event.type) {
      case ConnectionStateType.connecting:
        if (_wasDisconnected) {
          _reconnectAttempt++;
          _transitionTo(_BannerState.reconnecting);
        } else {
          _transitionTo(_BannerState.connecting);
        }
      case ConnectionStateType.connected:
        if (_wasDisconnected) {
          _transitionTo(_BannerState.recovered);
          _wasDisconnected = false;
          _reconnectAttempt = 0;
        } else {
          _transitionTo(_BannerState.connected);
        }
      case ConnectionStateType.disconnected:
      case ConnectionStateType.error:
        _wasDisconnected = true;
        _transitionTo(_BannerState.disconnected);
      case ConnectionStateType.fatal:
        // fatal 是终态：清 _wasDisconnected 与 _reconnectAttempt，
        // 后续 connecting 视为首次连接（而非"重连中"）。
        _wasDisconnected = false;
        _reconnectAttempt = 0;
        _transitionTo(_BannerState.fatal);
    }
  }

  @override
  Widget build(BuildContext context) {
    // 极光主题派生（aurora-page-scaffold 模式）
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final auroraColors = theme.extension<AuroraColors>();
    final isDark = theme.brightness == Brightness.dark;

    // 监听事件流
    //
    // Riverpod 3 在 ConsumerStatefulWidget 内，`ref.listen` 不会自动触发 widget
    // rebuild —— 它只跑回调。`_handleEvent` 改 `_state` / `controller`，但 build()
    // 不重跑 = UI 永远停在 idle 初始渲染（SlideTransition offset=-1.2 隐藏）。
    //
    // 显式包一层 setState 让 build() 重跑，UI 才能反映事件状态。
    // `mounted` 守卫防 dispose 后事件触发 setState 抛异常。
    ref.listen(connectionEventProvider, (_, next) {
      if (!mounted) return;
      final event = next.value;
      if (event == null) return;
      setState(() {
        _handleEvent(event);
      });
    });

    // 即使 idle 也保留 widget 树，让 SlideTransition 的 reverse() 动画可播。
    // idle 时 controller 已 reverse 到 0，offset=(0,-1.2) 自动隐藏于屏外。

    // 派生颜色（按状态）
    final (bg, accent, fg) = _colorsForState(
      isDark: isDark,
      auroraColors: auroraColors,
      scheme: scheme,
    );

    return Positioned(
      top: MediaQuery.paddingOf(context).top + 8,
      left: 8,
      right: 8,
      child: SlideTransition(
        position: _slide,
        child: Material(
          elevation: 4,
          borderRadius: BorderRadius.circular(AppSpacing.radiusXl),
          color: bg,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 12,
            ),
            child: Row(
              children: [
                _buildLeading(accent),
                const SizedBox(width: 12),
                Expanded(child: _buildMessage(fg)),
                if (_state == _BannerState.disconnected ||
                    _state == _BannerState.fatal)
                  _buildRetryButton(fg),
              ],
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
  }) {
    final bg = isDark && auroraColors != null
        ? auroraColors.seedDeep.withValues(alpha: 0.95)
        : scheme.surface;
    final fg = isDark && auroraColors != null
        ? auroraColors.onDeep.withValues(alpha: 0.8)
        : scheme.onSurface;
    final accent = switch (_state) {
      _BannerState.connecting ||
      _BannerState.reconnecting =>
        isDark && auroraColors != null
            ? auroraColors.aurora.withValues(alpha: 0.8)
            : scheme.tertiary,
      _BannerState.connected ||
      _BannerState.recovered =>
        isDark && auroraColors != null
            ? auroraColors.aurora
            : scheme.primary,
      _BannerState.disconnected ||
      _BannerState.fatal => scheme.error,
      _BannerState.idle => scheme.outline,
    };
    return (bg, accent, fg);
  }

  Widget _buildLeading(Color accent) {
    if (_state == _BannerState.idle) {
      // idle 时 leading 不渲染任何图样（reverse 滑出动画期间避免 error_outline 闪烁）
      return const SizedBox.shrink();
    }
    if (_state == _BannerState.connecting ||
        _state == _BannerState.reconnecting) {
      return SizedBox(
        width: 20,
        height: 20,
        child: CircularProgressIndicator(
          strokeWidth: 2,
          color: accent,
        ),
      );
    }
    return Container(
      width: 32,
      height: 32,
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.16),
        shape: BoxShape.circle,
      ),
      child: Icon(
        _state == _BannerState.connected || _state == _BannerState.recovered
            ? Icons.check_rounded
            : _state == _BannerState.disconnected
                ? Icons.cloud_off_rounded
                : Icons.error_outline_rounded,
        color: accent,
        size: 18,
      ),
    );
  }

  Widget _buildMessage(Color fg) {
    final text = switch (_state) {
      _BannerState.connecting => '连接中…',
      _BannerState.connected => '已连接',
      _BannerState.disconnected => '网络断开',
      _BannerState.reconnecting => '重连中… (第 $_reconnectAttempt 次)',
      _BannerState.fatal => '连接已停止',
      _BannerState.recovered => '已恢复',
      _BannerState.idle => '',
    };
    return Text(
      text,
      style: TextStyle(
        color: fg,
        fontSize: 14,
        fontWeight: FontWeight.w500,
      ),
    );
  }

  Widget _buildRetryButton(Color fg) {
    return TextButton(
      onPressed: () {
        ref.read(grpcConnectionProvider).forceReconnect();
      },
      child: Text(
        '重试',
        style: TextStyle(color: fg, fontSize: 14),
      ),
    );
  }
}
