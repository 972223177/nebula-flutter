import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';
import 'package:nebula_flutter/core/services/grpc/connection_quality.dart';
import 'package:nebula_flutter/core/widgets/nebula_scaffold.dart';
import 'package:nebula_flutter/core/widgets/nebula_app_bar.dart';
import 'package:nebula_flutter/core/widgets/debug/connection_debug_state.dart';

/// 连接状态调试页面（Phase 27 D-03 · A3 修复）。
///
/// Debug-only 页面，展示 ConnectionHealth 10 字段 + ReconnectStrategy detail
/// + ConnectionMetrics 7 字段 + PendingPool / Buffer size。
///
/// 极光主题：暗色下 onDeep@0.06 debug Card 底色（与 server_clock_debug_section 一致）。
///
/// A3 修复：原 page 用 4 个普通 `Provider<T>`，Riverpod 不在 T 内部字段变化时
/// rebuild。改为 `ref.watch(connectionDebugStateProvider)` 一次拿到全部状态。
class ConnectionDebugPage extends ConsumerWidget {
  const ConnectionDebugPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // debug-only 守卫（PLAN 27-04 + 威胁模型 T-27-10）
    if (kReleaseMode) return const SizedBox.shrink();

    // 极光主题派生（aurora-page-scaffold 模式）
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final auroraColors = theme.extension<AuroraColors>();
    final isDark = theme.brightness == Brightness.dark;

    final cardColor = isDark && auroraColors != null
        ? auroraColors.onDeep.withValues(alpha: 0.06)
        : scheme.surfaceContainerLow;
    final fg = isDark && auroraColors != null
        ? auroraColors.onDeep.withValues(alpha: 0.8)
        : scheme.onSurface;
    final labelFg = isDark && auroraColors != null
        ? auroraColors.onDeep.withValues(alpha: 0.5)
        : scheme.onSurfaceVariant;

    // A3 fix: 1s 轮询 + 事件订阅的 Notifier 包装，1 个 ref.watch 拿到全部状态
    final state = ref.watch(connectionDebugStateProvider);
    final health = state.health;
    final metrics = state.metrics;

    return NebulaScaffold(
      appBar: const NebulaAppBar(title: Text('连接状态')),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.md),
        children: [
          _section(context, 'ConnectionHealth', cardColor, fg, labelFg, [
            _row('latency', '${health.latency.inMilliseconds}ms', fg, labelFg),
            _row('lastHeartbeat', _fmtDateTime(health.lastHeartbeat), fg, labelFg),
            _row('reconnectCount', '${health.reconnectCount}', fg, labelFg),
            _row('uptime', _fmtDuration(health.uptime), fg, labelFg),
            _row('consecutiveFailures', '${health.consecutiveFailures}', fg, labelFg),
            _row('isInGrace', health.isInGrace ? '是' : '否', fg, labelFg),
            _row('lastReconnectAt', _fmtDateTime(health.lastReconnectAt), fg, labelFg),
            _row('lastError', health.lastError != null
                ? 'code=${health.lastError!.code}, msg=${health.lastError!.message}' : 'null', fg, labelFg),
            _row('healthScore', '${health.healthScore}/100', fg, labelFg),
            // #9 连接质量分级：good/fair/poor 三档，按质量着色便于调试时直观核对。
            _qualityRow(qualityFromHealth(health), fg, labelFg, isDark, auroraColors, scheme),
            _row('isAuthExpired', health.isAuthExpired ? '是' : '否', fg, labelFg),
          ]),
          const SizedBox(height: AppSpacing.md),
          _section(context, 'ReconnectStrategy', cardColor, fg, labelFg, [
            _row('detail', state.strategyDetail, fg, labelFg),
            _row('isBlocked', state.isReconnectBlocked ? '是' : '否', fg, labelFg),
          ]),
          const SizedBox(height: AppSpacing.md),
          _section(context, 'ConnectionMetrics', cardColor, fg, labelFg, [
            _row('totalReconnects', '${metrics.totalReconnects}', fg, labelFg),
            _row('lastRtt', '${metrics.lastRtt.inMilliseconds}ms', fg, labelFg),
            _row('avgRtt', '${metrics.avgRtt.inMilliseconds}ms', fg, labelFg),
            _row('backoffHits', '${metrics.backoffHits}', fg, labelFg),
            _row('pendingPoolSize', '${metrics.pendingPoolSize}', fg, labelFg),
            _row('bufferSize', '${metrics.bufferSize}', fg, labelFg),
            _row('bufferOverflowDropCount', '${metrics.bufferOverflowDropCount}', fg, labelFg),
            _row('bufferOverflowRejectCount', '${metrics.bufferOverflowRejectCount}', fg, labelFg),
            _row('uptime', _fmtDuration(metrics.uptime), fg, labelFg),
          ]),
          const SizedBox(height: AppSpacing.md),
          _section(context, 'Pool / Buffer', cardColor, fg, labelFg, [
            _row('pendingPoolSize (live)', '${state.pendingPoolSize}', fg, labelFg),
            _row('bufferSize (live)', '${state.bufferSize}', fg, labelFg),
          ]),
        ],
      ),
    );
  }

  Widget _section(
    BuildContext context,
    String title,
    Color cardColor,
    Color fg,
    Color labelFg,
    List<Widget> children,
  ) {
    return Card(
      color: cardColor,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: TextStyle(
                color: fg,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            ...children,
          ],
        ),
      ),
    );
  }

  Widget _row(String label, String value, Color fg, Color labelFg) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 160,
            child: Text(
              label,
              style: TextStyle(color: labelFg, fontSize: 13),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(color: fg, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }

  /// #9 连接质量分级行：value 按 good/fair/poor 着色（绿/黄/红），label 用 labelFg。
  Widget _qualityRow(
    ConnectionQuality quality,
    Color fg,
    Color labelFg,
    bool isDark,
    AuroraColors? auroraColors,
    ColorScheme scheme,
  ) {
    final valueColor = switch (quality) {
      ConnectionQuality.good =>
        isDark && auroraColors != null ? auroraColors.aurora : scheme.primary,
      ConnectionQuality.fair => scheme.tertiary,
      ConnectionQuality.poor => scheme.error,
    };
    final label = switch (quality) {
      ConnectionQuality.good => 'good',
      ConnectionQuality.fair => 'fair',
      ConnectionQuality.poor => 'poor',
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 160,
            child: Text(
              'quality',
              style: TextStyle(color: labelFg, fontSize: 13),
            ),
          ),
          Expanded(
            child: Text(
              label,
              style: TextStyle(color: valueColor, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }

  String _fmtDateTime(DateTime? dt) {
    if (dt == null) return 'null';
    return '${dt.hour.toString().padLeft(2, '0')}:'
        '${dt.minute.toString().padLeft(2, '0')}:'
        '${dt.second.toString().padLeft(2, '0')}';
  }

  String _fmtDuration(Duration d) {
    if (d == Duration.zero) return '0s';
    final m = d.inMinutes;
    final s = d.inSeconds % 60;
    if (m > 0) return '${m}m ${s}s';
    return '${s}s';
  }
}
