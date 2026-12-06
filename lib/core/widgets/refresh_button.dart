import 'dart:async';

import 'package:flutter/material.dart';

import 'package:nebula_flutter/core/theme/aurora_colors.dart';
import 'package:nebula_flutter/core/theme/theme_profile.dart';
import 'package:nebula_flutter/core/widgets/app_glow.dart';
import 'package:nebula_flutter/core/widgets/stroke_icon.dart';
import 'package:nebula_flutter/core/widgets/nebula_icon.dart';

/// 刷新按钮。
///
/// ```
/// idle ──tap──→ loading(进度环) ──true──→ ✓(画勾,1.5s) ──→ idle
///                                └─false──→ ✕(画叉,2.5s) ──→ idle
/// ```
class RefreshButton extends StatefulWidget {
  final Future<bool> Function() onRefresh;
  final double size;
  final Color? color;
  final String tooltip;
  final bool showBackground;

  const RefreshButton({
    super.key,
    required this.onRefresh,
    this.size = 20,
    this.color,
    this.tooltip = '刷新',
    this.showBackground = false,
  });

  @override
  State<RefreshButton> createState() => _RefreshButtonState();
}

class _RefreshButtonState extends State<RefreshButton>
    with SingleTickerProviderStateMixin {
  bool _loading = false;
  RefreshResult? _result;
  Timer? _autoRevertTimer;
  late final AnimationController _strokeCtrl;
  late final Animation<double> _strokeAnim;

  // P3 全改: _successColor 已废弃，success 走 build 内的 loadingColor 派生。
  // M3 语义色 error 仍用 scheme.error（破坏性语义合理）。
  Color _errorColor(ThemeData t) => t.colorScheme.error;

  static const _successDelay = Duration(milliseconds: 1500);
  static const _errorDelay = Duration(milliseconds: 2500);

  @override
  void initState() {
    super.initState();
    _strokeCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 350),
    );
    _strokeAnim = CurvedAnimation(parent: _strokeCtrl, curve: Curves.easeOut);
  }

  @override
  void dispose() {
    _autoRevertTimer?.cancel();
    _strokeCtrl.dispose();
    super.dispose();
  }

  Future<void> _onTap() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _result = null;
    });
    final ok = await widget.onRefresh();
    if (!mounted) return;
    setState(() {
      _loading = false;
      _result = ok ? RefreshResult.success : RefreshResult.error;
    });
    _strokeCtrl.forward(from: 0);
    _autoRevertTimer?.cancel();
    _autoRevertTimer = Timer(
      ok ? _successDelay : _errorDelay,
      () { if (mounted) setState(() => _result = null); },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    // P3 全改: 暗色下用 auroraColors.aurora 与极光场协调；light 保持 scheme.primary。
    final auroraColors = theme.extension<AuroraColors>();
    final isDark = theme.brightness == Brightness.dark;
    final loadingColor = (isDark && auroraColors != null)
        ? auroraColors.aurora
        : scheme.primary;
    // showBackground AI 按钮容器全栈级派生：暗色下走 onDeep@0.16（与 AI 按钮
    // 容器 / chat_input_bar.aiBtnBg / nebula_icon_cta 禁用态同源），light 保持 M3
    // 规范 secondaryContainer。
    final showBackgroundBg = isDark && auroraColors != null
        ? auroraColors.onDeep.withValues(alpha: 0.16)
        : scheme.secondaryContainer;
    final showBackgroundFg = isDark && auroraColors != null
        ? auroraColors.onDeep
        : scheme.onSecondaryContainer;
    final button = IconButton(
      style: widget.showBackground
          ? IconButton.styleFrom(
              backgroundColor: showBackgroundBg,
              foregroundColor: showBackgroundFg,
            )
          : null,
      icon: AnimatedSwitcher(
        duration: const Duration(milliseconds: 250),
        child: _buildIcon(theme, loadingColor),
      ),
      tooltip: _loading ? '刷新中…' : widget.tooltip,
      onPressed: _loading ? null : _onTap,
    );
    // 桌面端悬浮刷新按钮：裹一层品牌主色光晕，暗色极光风格下强化悬浮层次。
    if (widget.showBackground) {
      return AppGlow(
        glowColor: loadingColor,
        opacity: 0.3,
        blur: 20,
        borderRadius: context.shapeTokens.radiusFull,
        child: button,
      );
    }
    return button;
  }

  Widget _buildIcon(ThemeData theme, Color loadingColor) {
    if (_loading) {
      return SizedBox(
        key: const ValueKey('loading'),
        width: widget.size - 2,
        height: widget.size - 2,
        child: CircularProgressIndicator(
          strokeWidth: 2.5,
          color: widget.color ?? loadingColor,
        ),
      );
    }
    if (_result != null) {
      final isOk = _result == RefreshResult.success;
      return StrokeIcon(
        key: ValueKey('result-${_result!.name}'),
        size: widget.size,
        // P3 全改: success 状态也走 loadingColor 派生（与 loading/success 视觉一致），
        // error 仍用 scheme.error（破坏性语义色）。
        color: isOk ? loadingColor : _errorColor(theme),
        type: isOk ? StrokeType.check : StrokeType.cross,
        animation: _strokeAnim,
      );
    }
    return NebulaIcon(Icons.refresh,
        key: const ValueKey('idle'),
        size: widget.size,
        color: widget.color ?? theme.colorScheme.onSurfaceVariant);
  }
}
