/// 文件版 [StreamingTracer]（Phase 5 / OBS-01）。
///
/// 追加写本地文件（逐行 JSON，每行一条 [TraceEvent.toJson()]），并同步广播流。
/// 写入经串行化异步队列，**[不阻塞]** 调用线程（W1 修复）；提供 [dispose] 关闭底层
/// 流与控制器，避免长期持有泄漏（W3 修复）。
/// 依赖 [path_provider] 获取文档目录；不加密（§16 明确生产加密本 phase 不做）。
///
/// **接线状态**：预留实现，当前未接入生产组合根。生产环境可通过
/// `ChainedTracer([InMemoryTracer, FileTracer])` 注入，使 trace 事件
/// 同时写内存和文件（release mode 用）。当前仅 `InMemoryTracer` 接入。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'package:nebula_flutter/core/services/llm/core/skill_context_deps.dart';
import 'package:nebula_flutter/core/services/llm/observability/agent_tracer.dart';
import 'package:nebula_flutter/core/services/llm/observability/trace_event.dart';

/// 文件 tracer：追加写 + 广播流。
final class FileTracer extends Object implements StreamingTracer {
  final File _file;
  final StreamController<TraceEvent> _controller =
      StreamController<TraceEvent>.broadcast();

  /// 串行化写入/截断队列，保证文件操作不相互交错（避免 truncate 与 append 竞态）。
  Future<void>? _pending;

  /// 已 dispose 标志（WR-02）：dispose 后 [trace]/[reset] 快速 no-op，
  /// 避免并发调用下向已关闭的 stream 写入 / 竞态写盘。
  bool _disposed = false;

  FileTracer(String path) : _file = File(path);

  /// 在文档目录 `.nebula/traces/<session>.log` 下创建 tracer。
  static Future<FileTracer> create({String? session}) async {
    final dir = await getApplicationDocumentsDirectory();
    final tracesDir = Directory('${dir.path}/.nebula/traces');
    await tracesDir.create(recursive: true);
    // WR-04：ISO8601 含 `:` 在 Windows 文件名非法，统一替换为 `-` 保证跨平台安全。
    final name =
        session ?? DateTime.now().toIso8601String().replaceAll(':', '-');
    return FileTracer('${tracesDir.path}/$name.log');
  }

  @override
  Stream<TraceEvent> get stream => _controller.stream;

  @override
  void reset() {
    if (_disposed) return;
    // 截断排入写入队列尾部，确保先于它的已排队 append 全部落盘后再清空，
    // 避免「先截断再异步 append」造成的文件空洞/错位。流保持开启（W3 无关）。
    _pending = (_pending ?? Future<void>.value()).then(
      (_) => _file.writeAsString(''),
    );
  }

  /// 等待所有已排队的写入/截断完成（写盘落定）。
  ///
  /// 供关闭前或测试中对齐文件状态；无待处理任务时立即完成。
  Future<void> flush() => _pending ?? Future<void>.value();

  /// 关闭底层广播流与控制器（调试/工具用途，避免长期持有泄漏 —— W3）。
  ///
  /// 幂等：重复调用安全；dispose 后 [trace]/[reset] 快速 no-op（WR-02）。
  Future<void> dispose() async {
    if (_controller.isClosed) return;
    _disposed = true;
    await flush();
    await _controller.close();
  }

  @override
  void trace(String event, {Map<String, dynamic>? data}) {
    if (_disposed) return;
    final embedded = data?['__traceEvent'] as Map<String, dynamic>?;
    final ev = embedded != null
        ? TraceEvent.fromJson(embedded)
        : AgentTraceEvent(
            timestamp: DateTime.now(),
            stage: event,
            elapsedMs: 0,
          );
    _append(ev);
  }

  void _append(TraceEvent ev) {
    final line = '${jsonEncode(ev.toJson())}\n';
    // 异步追加写，不阻塞调用线程（W1）；经队列串行化，彼此不交错。
    _pending = (_pending ?? Future<void>.value()).then(
      (_) => _file.writeAsString(line, mode: FileMode.append, flush: true),
    );
    if (!_controller.isClosed) {
      _controller.add(ev);
    }
  }
}

/// 顶层工厂（替代 [AgentTracer] 工厂构造，避免跨文件循环依赖；详见 PLAN §A1）。
///
/// 给定 [path] 直接用；否则在文档目录创建 `<session>.log`。
Future<AgentTracer> fileTracer({String? path, String? session}) async {
  if (path != null) return FileTracer(path);
  return FileTracer.create(session: session);
}
