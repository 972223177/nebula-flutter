import 'package:flutter/material.dart';
import 'package:flutter/widget_previews.dart';

import 'package:nebula_flutter/core/theme/app_spacing.dart';
import 'package:nebula_flutter/core/theme/app_theme.dart';

/// 面板预览模式（仅用于 Widget Preview，不参与真实状态）。
enum _PreviewMode { polish, suggest }

/// AI 建议面板骨架预览（隔离，无 Riverpod / 原生依赖）。
///
/// 用于在 Widget Previewer 中对照项目 [AppTheme]（品牌蓝 `0xFF4A90D9` 派生）
/// 调 token / 间距 / 阴影，迭代到视觉协调、无布局溢出。真实实现见
/// [smart_reply_panel.dart]。
@Preview(name: 'AI 建议面板', group: 'SmartReply', size: Size(400, 520))
Widget smartReplyPanelSkeleton() {
  final scheme = AppTheme.light.colorScheme;
  final text = AppTheme.light.textTheme;
  return Theme(
    data: AppTheme.light,
    child: Material(
      color: scheme.surfaceContainerLow,
      borderRadius: const BorderRadius.vertical(
        top: Radius.circular(AppSpacing.radiusXl),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 顶部拖拽手柄（M3 32×4）。
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.sm),
            child: Center(
              child: Container(
                width: 32,
                height: 4,
                decoration: BoxDecoration(
                  color: scheme.onSurfaceVariant.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(AppSpacing.radiusXs),
                ),
              ),
            ),
          ),
          // 标题栏：标题 + 刷新 + 关闭。
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.lg,
              vertical: AppSpacing.sm,
            ),
            child: Row(
              children: [
                Text('AI 建议', style: text.titleMedium),
                const Spacer(),
                const Icon(Icons.refresh, size: 20),
                AppSpacing.gapSm,
                const Icon(Icons.close, size: 20),
              ],
            ),
          ),
          const Divider(height: 1),
          // 模式切换。
          Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: SegmentedButton<_PreviewMode>(
              segments: const [
                ButtonSegment(value: _PreviewMode.polish, label: Text('润色')),
                ButtonSegment(value: _PreviewMode.suggest, label: Text('建议')),
              ],
              selected: const {_PreviewMode.polish},
              showSelectedIcon: false,
              onSelectionChanged: _noop,
            ),
          ),
          // 候选卡片列表。
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
              children: [
                for (final t in const [
                  '你好，最近在忙什么呢？好久没聊了。',
                  '最近项目进展还顺利吗？',
                  '周末有空一起出来聚聚呀～',
                ])
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                    child: Card(
                      margin: EdgeInsets.zero,
                      elevation: 0,
                      color: scheme.surfaceContainerLow,
                      shape: RoundedRectangleBorder(
                        borderRadius:
                            BorderRadius.circular(AppSpacing.radiusMd),
                      ),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 48),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.md,
                            vertical: AppSpacing.sm,
                          ),
                          child: Text(
                            t,
                            style: text.bodyMedium
                                ?.copyWith(color: scheme.onSurface),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          // AIGC 合规标识（常驻底部）。
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.lg,
              vertical: AppSpacing.xs,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.auto_awesome, size: 14, color: scheme.onSurfaceVariant),
                AppSpacing.gapXs,
                Text(
                  '「AI」由 AI 生成，仅供参考',
                  style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

void _noop(Set<_PreviewMode> _) {}
