import 'dart:async';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';

import 'package:nebula_flutter/core/services/server_clock.dart';
import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';

/// ServerClock 调试面板（仅 debug 模式可见）。
///
/// 设计动机：现场排查"消息时间错乱"工单时,需要快速看到:
/// - **isSynced** 时钟是否已同步(登录后是否正常)
/// - **offsetMs** 客户端 vs 服务端偏差(正数=客户端快,负数=客户端慢)
/// - **minRttMs/avgRttMs** 样本 RTT,RTT 越小 offset 越可信
/// - **msSinceLastSync** 距离上次同步多久(> 10min 会自动重置样本队列)
/// - **sampleCount** 滑动窗口内样本数(应有值,空 = 未同步或被清空)
/// - **syncCount** 累计同步次数
///
/// 已知限制:
/// - release 包(非 debug)下整个 Section 不会渲染
/// - 实时刷新依赖 1s 定时器,但仅作用于"距上次同步"单行(见 [_LiveSinceLastSync]),
///   UI 不会因 serverClock 内部变化自动更新(serverClock 是无状态单例)
class ServerClockDebugSection extends StatelessWidget {
  const ServerClockDebugSection({super.key});

  @override
  Widget build(BuildContext context) {
    // 守卫:非 debug 模式直接返回空
    if (!kDebugMode) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final auroraColors = theme.extension<AuroraColors>();
    final isDark = theme.brightness == Brightness.dark;
    // debug 面板 Card 全栈级派生：暗色下走 onDeep@0.06（与 surfaceContainerLow
    // 对应，debug 风格略浅），light 保持 M3 stock surfaceContainerLow。
    final cardColor = isDark && auroraColors != null
        ? auroraColors.onDeep.withValues(alpha: 0.06)
        : scheme.surfaceContainerLow;
    final clock = serverClock;

    return Card(
      margin: AppSpacing.page,
      color: cardColor,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.bug_report_outlined, size: 18, color: scheme.tertiary),
                AppSpacing.gapSm,
                Text(
                  'ServerClock 调试',
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: scheme.tertiary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            AppSpacing.gapMd,
            _DebugRow(
              label: '已同步',
              value: clock.isSynced ? '是' : '否',
              highlight: !clock.isSynced,
            ),
            _DebugRow(
              label: 'offset',
              value: '${clock.offsetMs} ms',
              hint: '正数=客户端比服务端快',
            ),
            _DebugRow(
              label: '最小 RTT',
              value: clock.minRttMs != null ? '${clock.minRttMs} ms' : '(无)',
              hint: 'RTT 越小 offset 越可信',
            ),
            _DebugRow(
              label: '平均 RTT',
              value: clock.avgRttMs != null ? '${clock.avgRttMs} ms' : '(无)',
            ),
            // 仅此行每秒自愈（2.3：避免整 Card 高频重建）
            const _LiveSinceLastSync(),
            _DebugRow(label: '样本数', value: '${clock.sampleCount} / $kMaxSamples'),
            _DebugRow(label: '累计同步', value: '${clock.syncCount} 次'),
            _DebugRow(
              label: '服务端锚点',
              value: clock.lastServerNow > 0
                  ? '${clock.lastServerNow} ms'
                  : '(无)',
            ),
          ],
        ),
      ),
    );
  }
}

/// "距上次同步"实时行：自带 1s 定时器仅刷新本行文本，
/// 不再触发整张调试面板的重建（UI_CODE_REVIEW 2.3）。
class _LiveSinceLastSync extends StatelessWidget {
  const _LiveSinceLastSync();

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<int>(
      stream: Stream.periodic(const Duration(seconds: 1), (i) => i),
      builder: (context, _) {
        final ms = serverClock.msSinceLastSync;
        return _DebugRow(
          label: '距上次同步',
          value: _formatDuration(ms),
          warn: ms > 600000, // > 10min 警告
        );
      },
    );
  }
}

String _formatDuration(int ms) {
  if (ms < 0) return '${ms}ms';
  if (ms < 1000) return '$ms ms';
  final secs = ms ~/ 1000;
  if (secs < 60) return '${secs}s';
  final mins = secs ~/ 60;
  final remSecs = secs % 60;
  return '${mins}m${remSecs}s';
}

class _DebugRow extends StatelessWidget {
  final String label;
  final String value;
  final String? hint;
  final bool highlight; // 未同步时红色高亮
  final bool warn; // 阈值越界时黄色警告

  const _DebugRow({
    required this.label,
    required this.value,
    this.hint,
    this.highlight = false,
    this.warn = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final auroraColors = Theme.of(context).extension<AuroraColors>();

    Color? valueColor;
    if (highlight) {
      valueColor = auroraColors!.danger;
    } else if (warn) {
      valueColor = auroraColors!.warning;
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.spacingThird),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 88,
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  value,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                    color: valueColor,
                    fontWeight: valueColor != null ? FontWeight.w600 : null,
                  ),
                ),
                if (hint != null)
                  Text(
                    hint!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontSize: 10,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
