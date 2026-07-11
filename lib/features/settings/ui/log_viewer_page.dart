import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/nebula_logger.dart';
import '../../../core/widgets/top_notification.dart';

/// 日志查看页面。
///
/// 展示 NebulaLogger 内存缓冲中的日志记录，支持：
/// - 按 tag 筛选过滤（FilterChip）
/// - 按级别着色区分
/// - 长按复制单条日志
/// - AppBar 一键复制全部日志
/// - 1s 定时刷新（仅列表子组件，见 [_LogList]）
class LogViewerPage extends StatefulWidget {
  const LogViewerPage({super.key});

  @override
  State<LogViewerPage> createState() => _LogViewerPageState();
}

class _LogViewerPageState extends State<LogViewerPage> {
  String? _selectedTag;
  String? _seqFilter;
  final Set<int> _expandedIndices = {};
  final ScrollController _tagScrollController = ScrollController();

  @override
  void dispose() {
    _tagScrollController.dispose();
    super.dispose();
  }

  // ── 过滤后的日志列表 ──
  List<LogEntry> get _filteredEntries {
    var list = LogBuffer.entries;
    if (_selectedTag != null) {
      list = list.where((e) => e.tag == _selectedTag).toList();
    }
    if (_seqFilter != null) {
      list = list.where((e) => e.message.startsWith('$_seqFilter ')).toList();
    }
    return list;
  }

  // ── 去重 tag 列表 ──
  List<String> get _allTags {
    return LogBuffer.entries.map((e) => e.tag).toSet().toList()..sort();
  }

  // ── 复制 ──
  String _formatEntry(LogEntry e) {
    final ts =
        '${e.timestamp.hour.toString().padLeft(2, '0')}:'
        '${e.timestamp.minute.toString().padLeft(2, '0')}:'
        '${e.timestamp.second.toString().padLeft(2, '0')}.'
        '${e.timestamp.millisecond.toString().padLeft(3, '0')}';
    return '[$ts] [${e.level.label}] [${e.tag}] ${e.message}'
        '${e.error != null ? '\n${e.error}' : ''}'
        '${e.stackTrace != null ? '\n${e.stackTrace}' : ''}';
  }

  Future<void> _copyAll() async {
    final entries = _filteredEntries;
    if (entries.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('暂无日志'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      return;
    }
    final text = entries.map(_formatEntry).join('\n');
    try {
      await Clipboard.setData(ClipboardData(text: text));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('已复制 ${entries.length} 条日志'),
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('复制失败'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final tags = _allTags;

    // 统计各 tag 数量
    int countForTag(String tag) {
      return LogBuffer.entries.where((e) => e.tag == tag).length;
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('日志'),
        actions: [
          IconButton(
            icon: const Icon(Icons.delete_outline),
            tooltip: '清空全部',
            onPressed: () {
              LogBuffer.clear();
              setState(() {
                _selectedTag = null;
                _seqFilter = null;
                _expandedIndices.clear();
              });
            },
          ),
          IconButton(
            icon: const Icon(Icons.copy),
            tooltip: '复制全部',
            onPressed: _copyAll,
          ),
        ],
      ),
      body: Column(
        children: [
          // ── Tag 过滤栏 ──
          if (tags.isNotEmpty)
            Scrollbar(
              controller: _tagScrollController,
              thickness: 3,
              radius: const Radius.circular(AppSpacing.radiusSm),
              child: SizedBox(
                height: 48,
                child: ListView.separated(
                  controller: _tagScrollController,
                  scrollDirection: Axis.horizontal,
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.lg,
                    vertical: AppSpacing.sm,
                  ),
                  itemCount: tags.length + 1, // +1 for "全部"
                  separatorBuilder: (_, _) => AppSpacing.gapSm,
                  itemBuilder: (context, index) {
                    if (index == 0) {
                      final isSelected = _selectedTag == null;
                      return FilterChip(
                        label: Text('全部 (${LogBuffer.entries.length})',
                            style: textTheme.labelSmall),
                        selected: isSelected,
                        onSelected: (_) => setState(() => _selectedTag = null),
                      );
                    }
                    final tag = tags[index - 1];
                    final isSelected = _selectedTag == tag;
                    final count = countForTag(tag);
                    return FilterChip(
                      label: Text('$tag ($count)',
                          style: textTheme.labelSmall),
                      selected: isSelected,
                      onSelected: (_) => setState(
                          () => _selectedTag = isSelected ? null : tag),
                    );
                  },
                ),
              ),
            ),
          if (tags.isNotEmpty)
            Divider(height: 1, color: scheme.outlineVariant),

          // ── Seq 过滤指示器 ──
          if (_seqFilter != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.lg,
                vertical: AppSpacing.sm,
              ),
              color: scheme.primaryContainer.withValues(alpha: 0.3),
              child: Row(
                children: [
                  Icon(Icons.filter_alt, size: 16, color: scheme.primary),
                  AppSpacing.gapSm,
                  Text(
                    '$_seqFilter 关联日志',
                    style: textTheme.labelMedium?.copyWith(
                      color: scheme.primary,
                    ),
                  ),
                  const Spacer(),
                  InkWell(
                    borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
                    onTap: () => setState(() => _seqFilter = null),
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.xs),
                      child: Icon(Icons.close, size: 16, color: scheme.primary),
                    ),
                  ),
                ],
              ),
            ),

          // ── 日志列表（自带 1s 定时器，避免整页重建，见 2.3）──
          Expanded(
            child: _LogList(
              selectedTag: _selectedTag,
              seqFilter: _seqFilter,
              expandedIndices: _expandedIndices,
              onToggleExpand: (index) => setState(() {
                if (_expandedIndices.contains(index)) {
                  _expandedIndices.remove(index);
                } else {
                  _expandedIndices.add(index);
                }
              }),
              onFilterSeq: (seq) => setState(() => _seqFilter = seq),
            ),
          ),
        ],
      ),
    );
  }
}

/// 日志列表（仅此子组件每 1s 重读 [LogBuffer] 以显示新日志，
/// 父页不再整页 [setState]，消除非必要高频重建，见 UI_CODE_REVIEW 2.3）。
class _LogList extends StatefulWidget {
  final String? selectedTag;
  final String? seqFilter;
  final Set<int> expandedIndices;
  final ValueChanged<int> onToggleExpand;
  final ValueChanged<String> onFilterSeq;

  const _LogList({
    required this.selectedTag,
    required this.seqFilter,
    required this.expandedIndices,
    required this.onToggleExpand,
    required this.onFilterSeq,
  });

  @override
  State<_LogList> createState() => _LogListState();
}

class _LogListState extends State<_LogList> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    // 仅本列表每 1s 重读缓冲以显示新日志，不触发父页重建（2.3）。
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  List<LogEntry> get _filteredEntries {
    var list = LogBuffer.entries;
    if (widget.selectedTag != null) {
      list = list.where((e) => e.tag == widget.selectedTag).toList();
    }
    if (widget.seqFilter != null) {
      list = list.where((e) => e.message.startsWith('${widget.seqFilter} ')).toList();
    }
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final entries = _filteredEntries;

    if (entries.isEmpty) {
      return Center(
        child: Text(
          widget.selectedTag != null ? '该 tag 暂无日志' : '暂无日志',
          style: textTheme.bodyMedium?.copyWith(color: scheme.outline),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      itemCount: entries.length,
      itemBuilder: (context, index) {
        final entry = entries[index];
        final levelColor = _levelColor(entry.level, scheme);
        final bgColor = _levelBgColor(entry.level, scheme);
        final ts =
            '${entry.timestamp.hour.toString().padLeft(2, '0')}:'
            '${entry.timestamp.minute.toString().padLeft(2, '0')}:'
            '${entry.timestamp.second.toString().padLeft(2, '0')}';

        final seq = _extractSeq(entry.message);
        final canOverflow = _likelyOverflow(entry.message);
        final isExpanded = widget.expandedIndices.contains(index);

        return InkWell(
          onTap: canOverflow
              ? () => widget.onToggleExpand(index)
              : null,
          onLongPress: () => _copyEntry(entry),
          child: Container(
            color: bgColor,
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.lg,
              vertical: AppSpacing.xs,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 时间
                SizedBox(
                  width: 54,
                  child: Text(
                    ts,
                    style: textTheme.bodySmall?.copyWith(
                      color: scheme.outline,
                      fontFamily: 'monospace',
                    ),
                  ),
                ),
                // 级别标签
                SizedBox(
                  width: 44,
                  child: Text(
                    entry.level.label,
                    style: textTheme.bodySmall?.copyWith(
                      color: levelColor,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                // Tag + 消息
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (widget.selectedTag == null)
                        Text(
                          entry.tag,
                          style: textTheme.labelSmall?.copyWith(
                            color: scheme.primary,
                          ),
                        ),
                      _buildLogMessageText(
                        entry.message,
                        levelColor,
                        scheme.primary,
                        textTheme,
                        expanded: isExpanded,
                      ),
                      if (entry.error != null)
                        Text(
                          '${entry.error}',
                          style: textTheme.bodySmall?.copyWith(
                            color: scheme.error,
                            fontFamily: 'monospace',
                          ),
                          maxLines: 5,
                          overflow: TextOverflow.ellipsis,
                        ),
                    ],
                  ),
                ),
                // ── 操作图标 ──
                if (canOverflow || (seq != null && widget.seqFilter != seq))
                  Column(
                    children: [
                      if (canOverflow)
                        Icon(
                          isExpanded ? Icons.expand_less : Icons.expand_more,
                          size: 16,
                          color: scheme.outline,
                        ),
                      if (canOverflow && seq != null && widget.seqFilter != seq)
                        AppSpacing.gapSm,
                      if (seq != null && widget.seqFilter != seq)
                        GestureDetector(
                          onTap: () => widget.onFilterSeq(seq),
                          child: Icon(Icons.filter_alt_outlined,
                              size: 14, color: scheme.primary),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  // ── 复制单条（需 context，故置于 State 内） ──
  Future<void> _copyEntry(LogEntry entry) async {
    try {
      await Clipboard.setData(ClipboardData(text: _formatEntry(entry)));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('已复制'),
            behavior: SnackBarBehavior.floating,
            duration: Duration(seconds: 1),
          ),
        );
      }
    } catch (_) {}
  }

  String _formatEntry(LogEntry e) {
    final ts =
        '${e.timestamp.hour.toString().padLeft(2, '0')}:'
        '${e.timestamp.minute.toString().padLeft(2, '0')}:'
        '${e.timestamp.second.toString().padLeft(2, '0')}.'
        '${e.timestamp.millisecond.toString().padLeft(3, '0')}';
    return '[$ts] [${e.level.label}] [${e.tag}] ${e.message}'
        '${e.error != null ? '\n${e.error}' : ''}'
        '${e.stackTrace != null ? '\n${e.stackTrace}' : ''}';
  }
}

// ── 模块级共享辅助 ──

/// 从消息中提取序列号 `[N]`，无匹配时返回 null。
String? _extractSeq(String message) {
  if (message.isEmpty || message[0] != '[') return null;
  final close = message.indexOf(']');
  if (close <= 1) return null;
  final seq = message.substring(0, close + 1);
  return RegExp(r'^\[\d+]$').hasMatch(seq) ? seq : null;
}

/// 判断消息是否可能超出 10 行截断（按换行符启发式估算）。
bool _likelyOverflow(String message) =>
    '\n'.allMatches(message).length >= 10;

/// 级别 → 颜色。
Color _levelColor(LogLevel level, ColorScheme scheme) {
  return switch (level) {
    LogLevel.debug => scheme.outline,
    LogLevel.info => scheme.onSurface,
    LogLevel.warning => scheme.tertiary,
    LogLevel.error => scheme.error,
    LogLevel.fatal => scheme.onError,
  };
}

Color _levelBgColor(LogLevel level, ColorScheme scheme) {
  return switch (level) {
    LogLevel.fatal => scheme.error,
    _ => Colors.transparent,
  };
}

/// 消息富文本渲染（seq 带下划线提示可点击）。
Widget _buildLogMessageText(
  String message,
  Color color,
  Color seqColor,
  TextTheme textTheme, {
  bool expanded = false,
}) {
  final maxLines = expanded ? null : 10;
  final overflow = expanded ? null : TextOverflow.ellipsis;
  final seq = _extractSeq(message);
  if (seq == null) {
    return Text(
      message,
      style: textTheme.bodySmall?.copyWith(
        color: color,
        fontFamily: 'monospace',
      ),
      maxLines: maxLines,
      overflow: overflow,
    );
  }
  return RichText(
    maxLines: maxLines,
    overflow: overflow ?? TextOverflow.clip,
    text: TextSpan(
      children: [
        TextSpan(
          text: seq,
          style: textTheme.bodySmall?.copyWith(
            color: seqColor,
            fontFamily: 'monospace',
            fontWeight: FontWeight.w700,
            decoration: TextDecoration.underline,
            decorationColor: seqColor,
          ),
        ),
        TextSpan(
          text: message.substring(seq.length),
          style: textTheme.bodySmall?.copyWith(
            color: color,
            fontFamily: 'monospace',
          ),
        ),
      ],
    ),
  );
}
