import 'package:flutter/material.dart';

import 'package:nebula_flutter/core/theme/app_opacity.dart';

/// 泛型直角分段控件 — 忠实抽取自 `smart_reply_bar._ModeSegmented`
/// （D-13-04 组件抽取 + Phase 13 令牌增补）。
///
/// 设计定位：dumb 组件，仅暴露 `tabs` / `selected` / `onChanged`，
/// **不**耦合任何业务状态。`tabs` 为整行等分、直角无圆角、共享
/// `outlineVariant` 边界的等价分段，选中段取浅填充（克制取向，非 aurora
/// 渐变 pill，避免满屏极光），与 ROADMAP「直角」+ 现有克制 UX 对齐。
///
/// 视觉规格（与 `_ModeSegmented` 同款）：
/// - 整行 40dp 高，`BorderRadius.zero` 直角；
/// - 外层 `Container` 1px `outlineVariant` 边框 + 段间 `VerticalDivider`
///   同色分隔；
/// - 选中段浅填充取自 `colorScheme.secondaryContainer`，前景 `onSecondaryContainer`
///   （克制语义色，不取 aurora 品牌色）；
/// - 禁用段（`enabled:false`）保持可见但不可点（`InkWell.onTap=null` + 弱化前景），
///   对齐 b1「置灰保留可见」语义降级。
class NebulaSegmented<T> extends StatelessWidget {
  /// 分段定义：值 / 文案 / 可用性。
  final List<({T value, String label, bool enabled})> tabs;

  /// 当前选中值（与任一 [tabs.value] 匹配即高亮）。
  final T selected;

  /// 选中回调（仅 enabled 段触发）。
  final void Function(T) onChanged;

  /// 控件整体高度（默认 40dp，与原实现一致）。
  final double height;

  const NebulaSegmented({
    super.key,
    required this.tabs,
    required this.selected,
    required this.onChanged,
    this.height = 40,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      height: height,
      decoration: BoxDecoration(
        border: Border.all(color: scheme.outlineVariant),
        borderRadius: BorderRadius.zero,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (int i = 0; i < tabs.length; i++) ...[
            if (i > 0)
              VerticalDivider(
                width: 1,
                thickness: 1,
                color: scheme.outlineVariant,
              ),
            Expanded(
              child: _SegmentTab(
                tab: tabs[i],
                selected: selected == tabs[i].value,
                onTap: () => onChanged(tabs[i].value),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 单个分段 tab（[Expanded] 等分，选中浅填充 + 中间细分隔）。
///
/// 内部子组件：从 `_ModeTab` 抽取，自管直角样式（不依赖
/// [SegmentedButtonThemeData] 渲染，但主题层已注册该 token 作令牌位）。
class _SegmentTab<T> extends StatelessWidget {
  final ({T value, String label, bool enabled}) tab;
  final bool selected;
  final VoidCallback onTap;

  const _SegmentTab({
    required this.tab,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final enabled = tab.enabled;
    // 禁用段：保留可见但弱化前景（AppOpacity.disabled，与原实现一致）。
    final fg = enabled
        ? (selected ? scheme.onSecondaryContainer : scheme.onSurfaceVariant)
        : scheme.onSurfaceVariant.withValues(alpha: AppOpacity.disabled);
    return Material(
      color: selected ? scheme.secondaryContainer : Colors.transparent,
      child: InkWell(
        onTap: enabled ? onTap : null,
        child: Container(
          alignment: Alignment.center,
          child: Text(
            tab.label,
            style: textTheme.labelLarge?.copyWith(
              color: fg,
              fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
            ),
          ),
        ),
      ),
    );
  }
}
