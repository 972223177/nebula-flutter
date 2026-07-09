import 'dart:async';

import 'package:llamadart/llamadart.dart';

import '../../../core/utils/nebula_logger.dart';

/// LLM 推理通道薄封装层。
///
/// 封装 [LlamaEngine] 的无状态 `create()` API，提供简洁的
/// [load] / [streamChat] / [generateOnce] / [dispose] 方法，并内置
/// 超时保护与异常透传（不静默降级）。
///
/// [LlamaEngine] 自行管理后台 Isolate，本类**不**手动 `Isolate.spawn`。
class LlmEngineChannel {
  static final _log = NebulaLogger('LlmEngineChannel');

  final LlamaEngine _engine;

  /// 创建推理通道，底层使用 [LlamaBackend] 平台无关推理后端。
  LlmEngineChannel() : _engine = LlamaEngine(LlamaBackend());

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
    } catch (e, st) {
      _log.error('模型加载失败', error: e, stackTrace: st);
      rethrow;
    }
  }

  /// 基于完整对话历史 [history] 进行流式推理，返回增量文本块流。
  ///
  /// 内部以 30s 超时包裹：若原生推理挂起（疑似死锁），抛出 [TimeoutException]，
  /// 防止 UI 永久 spinner（AI-SPEC G3 / Pitfall 3）。
  /// [maxTokens] 限制生成长度，[temp] 控制采样温度。
  /// 投影与 R1 验证结论联动：使用 `c.choices.first.delta.content ?? ''`。
  /// [maxTokens] 限制生成长度，[temp] 控制采样温度，[penalty] 控制重复惩罚
  /// （llamadart 0.8.12 的 [GenerationParams] 仅提供合并 `penalty`，无独立的
  /// `presencePenalty`；此处由调用方按业务模式计算后透传）。
  /// 投影与 R1 验证结论联动：使用 `c.choices.first.delta.content ?? ''`。
  Stream<String> streamChat(
    List<LlamaChatMessage> history, {
    int maxTokens = 256,
    double temp = 0.4,
    double penalty = 1.1,
  }) {
    _log.debug('流式推理开始: history=${history.length} maxTokens=$maxTokens temp=$temp penalty=$penalty');
    return rawStream(history, maxTokens: maxTokens, temp: temp, penalty: penalty)
        .map((c) => c.choices.first.delta.content ?? '')
        .where((s) => s.isNotEmpty)
        .timeout(
          const Duration(seconds: 30),
          onTimeout: (sink) => sink.addError(
            TimeoutException('LLM 推理超时（疑似原生死锁）'),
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
  Stream<LlamaCompletionChunk> rawStream(
    List<LlamaChatMessage> history, {
    required int maxTokens,
    required double temp,
    double penalty = 1.1,
  }) {
    return _engine.create(
      history,
      params: GenerationParams(
        maxTokens: maxTokens,
        temp: temp,
        penalty: penalty,
        topP: 0.9,
        stopSequences: const ['<|im_end|>', '\n\n\n'],
      ),
    );
  }

  /// 单次生成：将 [prompt] 作为单条用户消息进行 [streamChat]，聚合为完整字符串。
  ///
  /// [maxTokens] 限制生成长度。用于非流式场景（如输入润色、一次性补全）。
  Future<String> generateOnce(String prompt, {int maxTokens = 64}) async {
    final buf = StringBuffer();
    await for (final t in streamChat(
      [LlamaChatMessage.fromText(role: LlamaChatRole.user, text: prompt)],
      maxTokens: maxTokens,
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

  /// 释放底层原生资源（GPU/内存），必须显式调用（AI-SPEC Pitfall 2）。
  Future<void> dispose() {
    _log.info('释放 LLM 引擎原生资源');
    return _engine.dispose();
  }
}
