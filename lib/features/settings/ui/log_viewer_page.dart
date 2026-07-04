import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/nebula_logger.dart';

/// 日志查看页面。
///
/// 展示 NebulaLogger 内存缓冲中的日志记录，支持：
/// - 按 tag 筛选过滤（FilterChip）
/// - 按级别着色区分
/// - 长按复制单条日志
/// - AppBar 一键复制全部日志
/// - 1s 定时刷新
class LogViewerPage extends StatefulWidget {
  const LogViewerPage({super.key});

  @override
  State<LogViewerPage> createState() => _LogViewerPageState();
}

class _LogViewerPageState extends State<LogViewerPage> {
  Timer? _refreshTimer;
  String? _selectedTag;
  final ScrollController _tagScrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _refreshTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _tagScrollController.dispose();
    super.dispose();
  }

  // ── 过滤后的日志列表 ──
  List<LogEntry> get _filteredEntries {
    final all = LogBuffer.entries;
    if (_selectedTag == null) return all;
    return all.where((e) => e.tag == _selectedTag).toList();
  }

  // ── 去重 tag 列表 ──
  List<String> get _allTags {
    return LogBuffer.entries.map((e) => e.tag).toSet().toList()..sort();
  }

  // ── 级别 → 颜色 ──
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
    final text = _filteredEntries.map(_formatEntry).join('\n');
    try {
      await Clipboard.setData(ClipboardData(text: text));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('已复制 ${_filteredEntries.length} 条日志'),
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

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final entries = _filteredEntries;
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
            onPressed: entries.isEmpty ? null : () {
              LogBuffer.clear();
              setState(() => _selectedTag = null);
            },
          ),
          IconButton(
            icon: const Icon(Icons.copy),
            tooltip: '复制全部',
            onPressed: entries.isEmpty ? null : _copyAll,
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
                      onSelected: (_) =>
                          setState(() => _selectedTag = null),
                    );
                  }
                  final tag = tags[index - 1];
                  final isSelected = _selectedTag == tag;
                  final count = countForTag(tag);
                  return FilterChip(
                    label: Text('$tag ($count)',
                        style: textTheme.labelSmall),
                    selected: isSelected,
                    onSelected: (_) =>
                        setState(() => _selectedTag = isSelected ? null : tag),
                  );
                },
              ),
              ),
            ),
          if (tags.isNotEmpty)
            Divider(height: 1, color: scheme.outlineVariant),

          // ── 日志列表 ──
          Expanded(
            child: entries.isEmpty
                ? Center(
                    child: Text(
                      _selectedTag != null
                          ? '该 tag 暂无日志'
                          : '暂无日志',
                      style: textTheme.bodyMedium?.copyWith(
                        color: scheme.outline,
                      ),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(
                      vertical: AppSpacing.xs,
                    ),
                    itemCount: entries.length,
                    itemBuilder: (context, index) {
                      final entry = entries[index];
                      final levelColor = _levelColor(entry.level, scheme);
                      final bgColor = _levelBgColor(entry.level, scheme);
                      final ts =
                          '${entry.timestamp.hour.toString().padLeft(2, '0')}:'
                          '${entry.timestamp.minute.toString().padLeft(2, '0')}:'
                          '${entry.timestamp.second.toString().padLeft(2, '0')}';

                      return InkWell(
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
                                  crossAxisAlignment:
                                      CrossAxisAlignment.start,
                                  children: [
                                    if (_selectedTag == null)
                                      Text(
                                        entry.tag,
                                        style: textTheme.labelSmall?.copyWith(
                                          color: scheme.primary,
                                        ),
                                      ),
                                    Text(
                                      entry.message,
                                      style: textTheme.bodySmall?.copyWith(
                                        color: levelColor,
                                        fontFamily: 'monospace',
                                      ),
                                      maxLines: 10,
                                      overflow: TextOverflow.ellipsis,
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
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
