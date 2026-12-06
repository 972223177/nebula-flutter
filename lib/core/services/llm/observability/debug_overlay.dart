/// 开发者模式可见的实时 trace 调试页（Phase 5 / OBS-03）。
///
/// 订阅 [debugTracerProvider] 的 [StreamingTracer.stream]，实时展示最近 Skill /
/// Agent trace（skill 名 / 耗时 / input 摘要 / output 摘要 / error 标红）。
///
/// 取色全部走 [AuroraColors] 暗色极光派生（[isDark] 守卫 + [withValues]），
/// 无硬编码颜色；列表状态以 [ValueNotifier] + [ListenableBuilder] 局部重建，
/// 不触发整树 [setState]（大 Widget 禁 setState 约束）。
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/theme/aurora_colors.dart';
import 'package:nebula_flutter/core/services/llm/observability/agent_tracer.dart';
import 'package:nebula_flutter/core/services/llm/observability/debug_overlay_provider.dart';
import 'package:nebula_flutter/core/services/llm/observability/trace_event.dart';

/// 开发者模式入口：opt-in 手工挂载（不在 build 中自动断言 [kDebugMode]）。
///
/// 调用方自行决定挂载时机（如 debug FAB），符合 §16.1.1「初版可简单 show()」。
Future<void> showDebugOverlay(BuildContext context) => Navigator.of(
  context,
).push(MaterialPageRoute<dynamic>(builder: (_) => const DebugOverlay()));

/// 实时 trace 调试页。
class DebugOverlay extends ConsumerStatefulWidget {
  const DebugOverlay({super.key});

  @override
  ConsumerState<DebugOverlay> createState() => _DebugOverlayState();
}

class _DebugOverlayState extends ConsumerState<DebugOverlay> {
  final ValueNotifier<List<TraceEvent>> _events =
      ValueNotifier<List<TraceEvent>>(const []);
  StreamSubscription<TraceEvent>? _sub;

  @override
  void initState() {
    super.initState();
    final tracer = ref.read(debugTracerProvider);
    _sub = tracer.stream.listen(
      (ev) {
        _events.value = <TraceEvent>[..._events.value, ev];
      },
      onError: (Object e, StackTrace? st) {
        // 仅记录，不阻断 UI：tracer 流异常不应让调试页崩溃或卡死在旧数据。
        debugPrint('DebugOverlay trace stream error: $e');
      },
    );
  }

  @override
  void dispose() {
    _sub?.cancel();
    _events.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final aurora = theme.extension<AuroraColors>();
    return Scaffold(
      // 暗色下与页面底同源（调色板共享中性墨底）；light 交给 stock M3。
      backgroundColor: isDark ? theme.scaffoldBackgroundColor : null,
      appBar: AppBar(
        title: const Text('Trace 调试'),
        backgroundColor: Colors.transparent,
        actions: [
          IconButton(
            icon: const Icon(Icons.clear_all),
            tooltip: '清空',
            onPressed: () {
              ref.read(debugTracerProvider).reset();
              _events.value = const [];
            },
          ),
        ],
      ),
      body: ValueListenableBuilder<List<TraceEvent>>(
        valueListenable: _events,
        builder: (context, events, _) {
          if (events.isEmpty) {
            return Center(
              child: Text(
                '暂无 trace 事件',
                style: TextStyle(color: isDark ? aurora?.onDeepMuted : null),
              ),
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.all(12),
            itemCount: events.length,
            itemBuilder: (context, i) {
              final ev = events[events.length - 1 - i];
              return _TraceCard(event: ev, isDark: isDark, aurora: aurora);
            },
          );
        },
      ),
    );
  }
}

/// 单条 trace 卡片（局部子 Widget，避免父树随列表重建）。
class _TraceCard extends StatelessWidget {
  final TraceEvent event;
  final bool isDark;
  final AuroraColors? aurora;

  const _TraceCard({
    required this.event,
    required this.isDark,
    required this.aurora,
  });

  @override
  Widget build(BuildContext context) {
    final isSkill = event is SkillTraceEvent;
    final title = isSkill
        ? (event as SkillTraceEvent).skillName
        : (event as AgentTraceEvent).stage;
    final error = isSkill ? (event as SkillTraceEvent).error : null;
    final elapsedMs = isSkill
        ? (event as SkillTraceEvent).elapsedMs
        : (event as AgentTraceEvent).elapsedMs;

    final cardColor = isDark
        ? ((aurora?.onDeep)?.withValues(alpha: 0.08) ??
              Theme.of(context).colorScheme.surfaceContainer)
        : Theme.of(context).colorScheme.surfaceContainer;
    final accent = isDark
        ? (aurora?.aurora)
        : Theme.of(context).colorScheme.primary;
    final fg = isDark
        ? (aurora?.onDeep)
        : Theme.of(context).colorScheme.onSurface;
    final muted = isDark
        ? (aurora?.onDeepMuted)
        : Theme.of(context).colorScheme.onSurfaceVariant;

    return Card(
      color: cardColor,
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.bug_report, size: 16, color: accent),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(color: fg, fontWeight: FontWeight.w600),
                  ),
                ),
                Text(
                  '${elapsedMs}ms',
                  style: TextStyle(color: muted, fontSize: 12),
                ),
              ],
            ),
            if (error != null) ...[
              const SizedBox(height: 4),
              Text(
                'error: $error',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.error,
                  fontSize: 12,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
