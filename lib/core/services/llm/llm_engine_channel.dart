import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:llamadart/llamadart.dart';

import 'package:nebula_flutter/core/utils/ai_smart_reply_log.dart';
import 'package:nebula_flutter/core/services/platform_capability/platform_capability_interface.dart';
import 'package:nebula_flutter/core/services/llm/runtime/inference_channel.dart';

/// LLM 推理通道薄封装层。
///
/// 封装 [LlamaEngine] 的无状态 `create()` API，提供简洁的
/// [load] / [streamChat] / [generateOnce] / [dispose] 方法，并内置
/// 超时保护与异常透传（不静默降级）。
///
/// [LlamaEngine] 自行管理后台 Isolate，本类**不**手动 `Isolate.spawn`。
class LlmEngineChannel implements InferenceChannel {
  static final _log = const AiSmartReplyLog('LlmEngineChannel');

  /// 「already in progress」重试上限：llamadart llama.cpp 后端的生成占用锁
  /// （_activeCancelToken）在取消后要等 worker 观察到取消标志并回终端响应才释放。
  /// 真机实测（0.5B CPU，minicpm5）：纯文本轮首块判别在 **prompt eval 中途**
  /// 取消流时，worker 直到 eval 完成才轮询取消标志——锁可保持 5s+（首块本身
  /// 就要 ~5.4s）。重试窗口须覆盖该释放延迟。
  @visibleForTesting
  static const int busyRetryMax = 60;

  /// 重试间隔（60 × 500ms ≈ 30s 上限；超过仍撞锁则透传错误，不无界等待）。
  @visibleForTesting
  static const Duration busyRetryDelay = Duration(milliseconds: 500);

  final LlamaEngine _engine;

  /// 模型加载后引擎真实选中的后端（如 metal/vulkan/cpu）。
  /// 由 [load] 在加载成功后回写；未加载或获取失败时保持 null，
  /// 由上层（[ModelManager]）回退到能力探测的预测值。
  GpuBackend? _loadedBackend;

  /// 创建推理通道，底层使用 [LlamaBackend] 平台无关推理后端。
  ///
  /// [_busyRetryMax] / [_busyRetryDelay] 可注入（测试用短间隔避免真实等待；
  /// 生产保持默认）。
  LlmEngineChannel({
    this._busyRetryMax = LlmEngineChannel.busyRetryMax,
    this._busyRetryDelay = LlmEngineChannel.busyRetryDelay,
  })  : _engine = LlamaEngine(LlamaBackend());

  final int _busyRetryMax;
  final Duration _busyRetryDelay;

  /// 从本地 [modelPath] 加载 GGUF 模型。
  ///
  /// [contextSize] 控制上下文窗口（token 数，默认 2048）。
  /// 加载失败时抛出 [LlamaModelException]，由调用方（Phase 8）捕获并转为
  /// 明确的不支持状态，不在此静默吞错。
  Future<void> load(String modelPath, {int contextSize = 2048}) async {
    _log.info('加载 GGUF 模型: $modelPath (contextSize=$contextSize)');
    final sw = Stopwatch()..start();
    try {
      await _engine.loadModel(
        modelPath,
        modelParams: ModelParams(
          contextSize: contextSize,
          gpuLayers: ModelParams.maxGpuLayers,
          preferredBackend: GpuBackend.auto,
        ),
      );
      _log.info('模型加载完成 (${sw.elapsedMilliseconds}ms)');
      // 加载完成后回写引擎真实选中的后端（如 Metal/Vulkan/CPU），供运行模式提示
      // 与设置页展示真实情况——此前只能依赖能力探测的预测值（桌面恒为 auto）。
      // getBackendName 在加载失败时不一定有效，故置于此处（成功后）并以 try 兜底，
      // 异常时置 null，由上层回退预测值。
      try {
        _loadedBackend =
            CapabilityFacts.gpuBackendFromDisplayName(await _engine.getBackendName());
      } catch (_) {
        _loadedBackend = null;
      }
    } catch (e, st) {
      _log.error('模型加载失败', error: e, stackTrace: st);
      rethrow;
    }
  }

  /// 基于完整对话历史 [history] 进行流式推理，返回增量文本块流。
  ///
  /// 内部以 30s 超时包裹：若原生推理挂起（疑似死锁），抛出 [TimeoutException]，
  /// 防止 UI 永久 spinner（AI-SPEC G3 / Pitfall 3）。
  /// [maxTokens] 限制生成长度，[temp] 控制采样温度，[penalty] 控制重复惩罚
  /// （llamadart 0.8.12 的 [GenerationParams] 仅提供合并 `penalty`，无独立的
  /// `presencePenalty`；此处由调用方按业务模式计算后透传）。
  /// [enableThinking] 关闭模型思考链（默认 false）：Qwen3/MiniCPM5 等模型默认
  /// 会吐 `<think>...</think>` 思考块，污染候选解析（09-09 修复：智能回复场景
  /// 不需要推理过程，关闭后可避免「生成失败 / 一串字符串」）。
  /// 投影与 R1 验证结论联动：使用 `c.choices.first.delta.content ?? ''`。
  @override
  Stream<String> streamChat(
    List<LlamaChatMessage> history, {
    int maxTokens = 256,
    double temp = 0.4,
    double penalty = 1.1,
    bool enableThinking = false,
    String? grammar,
  }) {
    _log.debug('流式推理开始: history=${history.length} maxTokens=$maxTokens temp=$temp penalty=$penalty thinking=$enableThinking grammar=${grammar != null}');
    return _retryBusy(
      () => rawStream(
        history,
        maxTokens: maxTokens,
        temp: temp,
        penalty: penalty,
        enableThinking: enableThinking,
        grammar: grammar,
      )
          .map((c) => c.choices.first.delta.content ?? '')
          .where((s) => s.isNotEmpty)
          .timeout(
            const Duration(seconds: 30),
            onTimeout: (sink) => sink.addError(
              TimeoutException('LLM 推理超时（疑似原生死锁）'),
            ),
          ),
    );
  }

  /// 调用底层 [LlamaEngine.create] 获取原始 chunk 流。
  ///
  /// 抽为独立（可被子类覆盖）方法，便于测试注入挂起/错误流以验证
  /// [streamChat] 的超时与投影逻辑（不依赖真实模型加载）。
  ///
  /// [penalty] 由调用方按业务模式计算后透传（llamadart 0.8.12 无独立
  /// `presencePenalty`，合并 [GenerationParams.penalty] 即 ROADMAP 的
  /// `presence_penalty` 近似）。
  /// [enableThinking] 透传至 [LlamaEngine.create]（默认 false，关闭思考链）。
  Stream<LlamaCompletionChunk> rawStream(
    List<LlamaChatMessage> history, {
    required int maxTokens,
    required double temp,
    double penalty = 1.1,
    bool enableThinking = false,
    String? grammar,
  }) {
    return _engine.create(
      history,
      params: GenerationParams(
        maxTokens: maxTokens,
        temp: temp,
        penalty: penalty,
        topP: 0.9,
        stopSequences: const ['<|im_end|>', '\n\n\n'],
        // GBNF 受控解码：在采样层强制模型只能产出可解析结构，从根本上替代
        // 对自由文本做逐 token 正则解析的脆弱做法（弱模型吐符号乱码也被挡在
        // 结构之外）。为 null 时不启用（非结构化生成场景）。
        grammar: grammar,
      ),
      enableThinking: enableThinking,
    );
  }

  /// 对「llama.cpp generation is already in progress」做有界重试。
  ///
  /// llamadart llama.cpp 后端的生成占用锁（[_activeCancelToken]）在取消后是
  /// **异步释放**的：`sub.cancel()` 只置原生取消标志并关 Dart 端控制器，worker
  /// 观察到标志、发出终端 Done/Error 后锁才真正清空。此窗口（毫秒～秒级，prompt
  /// eval 慢时更长）内任何新 `create` 都会立即以 `StateError('llama.cpp generation
  /// is already in progress.')` 失败——多轮发送「上一轮抢占后立刻启新」即撞此锁。
  ///
  /// 本方法把该竞态收敛在 channel 内：首帧收到该错误时取消订阅、等待
  /// [busyRetryDelay] 后重建流（再次 `create`），最多 [busyRetryMax] 次；
  /// 超过仍撞锁则透传错误（有界，不无界等待，不掩盖真实引擎故障）。
  ///
  /// [build] 每次调用重建底层流（含 `_engine.create`）；同步抛异常也按同一
  /// 规则判断是否重试。
  Stream<String> _retryBusy(Stream<String> Function() build) {
    final controller = StreamController<String>();
    StreamSubscription<String>? sub;
    Timer? retryTimer;
    var attempts = 0;

    // 2026-09-01 修正：llamadart 把后端 `StateError('llama.cpp generation is
    // already in progress.')` **包装成 LlamaException('Generation failed',
    // cause)** 抛给调用方（类型不是 StateError）。按类型匹配会漏判 → 撞锁错误
    // 直接透传、重试失效（真机必现：纯文本轮取消后 worker 在 prompt eval 中途
    // 不轮询取消标志，锁可保持数秒，第二次生成必撞）。改按**消息内容**匹配，
    // 与 llamadart 的包装形式解耦。
    bool isBusyError(Object e) => e.toString().contains('already in progress');

    void tryStart() {
      Stream<String>? stream;
      try {
        stream = build();
      } catch (e, st) {
        if (isBusyError(e) && attempts < _busyRetryMax) {
          attempts++;
          retryTimer = Timer(_busyRetryDelay, tryStart);
          return;
        }
        _log.error('streamChat 同步启动失败: $e', error: e, stackTrace: st);
        if (!controller.isClosed) controller.addError(e, st);
        return;
      }
      sub = stream.listen(
        (s) {
          if (!controller.isClosed) controller.add(s);
        },
        onError: (e, st) {
          if (isBusyError(e) && attempts < _busyRetryMax) {
            attempts++;
            sub?.cancel();
            _log.warning('streamChat 撞 native 生成锁，重试第 $attempts 次（等释放）');
            retryTimer = Timer(_busyRetryDelay, tryStart);
          } else {
            // 非撞锁错误（或重试耗尽）：显式取消底层订阅（cancelOnError 兜底
            // 但双保险）——llamadart 后端 onCancel 会置原生取消标志，尽量让
            // worker 释放 context，避免「失败后引擎仍 busy → 下一条 already in
            // progress」。同时记录**完整内因**（'Generation failed' 的真实 cause
            // 被包装在 LlamaInferenceException 内），供真机诊断定位根因。
            sub?.cancel();
            _log.error('streamChat 生成失败: $e', error: e, stackTrace: st);
            if (!controller.isClosed) controller.addError(e, st);
          }
        },
        onDone: () {
          if (!controller.isClosed) controller.close();
        },
        cancelOnError: true,
      );
    }

    controller.onCancel = () {
      retryTimer?.cancel();
      sub?.cancel();
    };

    tryStart();
    return controller.stream;
  }

  /// 单次生成：将 [prompt] 作为单条用户消息进行 [streamChat]，聚合为完整字符串。
  ///
  /// [maxTokens] 限制生成长度。用于非流式场景（如输入润色、一次性补全）。
  /// [enableThinking] 默认 false（与 [streamChat] 一致，关闭思考链）。
  Future<String> generateOnce(
    String prompt, {
    int maxTokens = 64,
    bool enableThinking = false,
  }) async {
    final buf = StringBuffer();
    await for (final t in streamChat(
      [LlamaChatMessage.fromText(role: LlamaChatRole.user, text: prompt)],
      maxTokens: maxTokens,
      enableThinking: enableThinking,
    )) {
      buf.write(t);
    }
    return buf.toString();
  }

  /// 文本向量化（embedding 槽委托）。
  ///
  /// 对齐 llamadart `LlamaEngine.embed`（`engine.dart:723`），返回 L2 归一化后的
  /// 稠密向量。embedding 槽未加载模型时由 [ModelManager.embed] 抛
  /// [ModelLoadException]，本通道仅做直转委托，异常透传。
  Future<List<double>> embed(String text, {bool normalize = true}) =>
      _engine.embed(text, normalize: normalize);

  /// 批量文本向量化（embedding 槽委托）。
  ///
  /// 对齐 llamadart `LlamaEngine.embedBatch`（`engine.dart:740`）。
  Future<List<List<double>>> embedBatch(List<String> texts,
          {bool normalize = true}) =>
      _engine.embedBatch(texts, normalize: normalize);

  /// 引擎是否已加载模型并就绪。
  bool get isReady => _engine.isReady;

  /// 模型加载后引擎真实选中的后端（如 metal/vulkan/cpu），未加载或获取失败时 null。
  GpuBackend? get loadedBackend => _loadedBackend;

  /// 释放底层原生资源（GPU/内存），必须显式调用（AI-SPEC Pitfall 2）。
  Future<void> dispose() {
    _log.info('释放 LLM 引擎原生资源');
    _loadedBackend = null;
    return _engine.dispose();
  }

  /// 调试用：将 [messages] 按 GGUF 内嵌 chat template 渲染为模型实际接收的完整
  /// prompt 文本。仅用于诊断 chat template 是否被正确套用（如 MiniCPM5 是否被
  /// 格式化为预期模板、是否缺 system），不参与推理。需引擎已加载，异常由调用方捕获。
  Future<String> renderPrompt(List<LlamaChatMessage> messages) =>
      _engine.chatTemplate(messages).then((r) => r.prompt);
}
