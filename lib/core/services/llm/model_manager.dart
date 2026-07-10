import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:llamadart/llamadart.dart';

import '../../../core/utils/ai_smart_reply_log.dart';
import '../platform_capability/platform_capability_detector.dart';
import '../platform_capability/platform_capability_interface.dart';
import '../../../features/model_management/data/models/model_info.dart';
import '../../../features/model_management/data/repositories/model_storage_repository.dart';
import 'llm_engine_channel.dart';
import 'llm_memory_gate.dart';

/// 模型槽位（D-02）：聊天推理槽 / 语义向量槽。
///
/// 两槽各自独立加载、引用计数与状态器，互不干扰（可同时驻留，
/// 实现语义检索与聊天推理并行）。
enum ModelSlot { chat, embedding }

/// 模型加载态（二元态，无百分比进度）。
///
/// 加载为 `loading` / `ready` / `error` 三态，UI 用遮罩而不显示百分比
/// （llamadart 0.8.12 不存在 LoadProgressEvent，A-4 确认移除）。
sealed class ModelLoadStatus {
  const ModelLoadStatus();
}

/// 加载中（初始态 / 正在加载 / 已卸载待加载）。
final class ModelLoadStatusLoading extends ModelLoadStatus {
  const ModelLoadStatusLoading();
}

/// 加载完成，推理可用。
final class ModelLoadStatusReady extends ModelLoadStatus {
  const ModelLoadStatusReady();
}

/// 加载失败，[detail] 为错误描述。
final class ModelLoadStatusError extends ModelLoadStatus {
  /// 构造错误态。
  const ModelLoadStatusError(this.detail);

  /// 错误描述。
  final String detail;
}

/// 端侧模型生命周期 Owner（全局，跨 Feature 共享）。
///
/// 封装 [load]（canLoadModel 内存预检 + 二元态加载）/ [unload]（引用计数）/
/// [generateStream]（委托 [LlmEngineChannel.streamChat] + 单推理队列）/
/// [embed] / [embedBatch]（委托 embedding 槽通道）/ [forceUnload]（auth 登出）。
/// 依赖抽象 [LlmEngineChannel] 与 [PlatformCapabilityDetector]，便于 Fake 注入
/// （不依赖真实模型）。
///
/// 设计要点：
/// - lazy load：首次推理/聊天页触发，ModelSetupPage 不主动加载。
/// - 单推理队列：因 [LlmEngineChannel] 的取消是全局性的，同一时刻仅一条
///   推理在跑，新请求 await 前一条流结束（R-2 缓解）。
/// - 引用计数：load 幂等（同 id 不重复 load，仅 ++），计数归零才 dispose。
/// - 双槽（D-02）：chat / embedding 各自独立计数、状态器与通道。
class ModelManager {
  static final _log = AiSmartReplyLog('ModelManager');

  /// 调试开关：置 [true] 后 [generateStream] 会在推理前打印模型实际接收的
  /// 渲染后 prompt（套用 GGUF chat template）。用于确诊弱模型吐乱码到底是
  /// 「grammar 把模型带崩」还是「chat template 没套对」。默认关闭，零开销。
  static const bool kDumpRenderedPrompt = false;

  /// 构造注入四个抽象依赖（均可 Fake）：
  /// [channel] 聊天推理通道、[embedChannel] 语义向量通道、
  /// [detector] 平台能力、[storage] 模型存储。
  ModelManager(this._channel, this._embedChannel, this._detector, this._storage);

  final LlmEngineChannel _channel;
  final LlmEngineChannel _embedChannel;
  final PlatformCapabilityDetector _detector;
  final ModelStorageRepository _storage;

  // ---- chat 槽 ----
  final ValueNotifier<ModelLoadStatus> _chatStatus =
      ValueNotifier(const ModelLoadStatusLoading());
  int _chatRef = 0;
  String? _chatLoadedId;
  String? _chatBackend;
  int? _chatLoadedSizeBytes;
  Completer<void>? _chatInflight;

  // ---- embedding 槽 ----
  final ValueNotifier<ModelLoadStatus> _embedStatus =
      ValueNotifier(const ModelLoadStatusLoading());
  int _embedRef = 0;
  String? _embedLoadedId;
  int? _embedLoadedSizeBytes;
  Completer<void>? _embedInflight;

  /// 资源是否已释放（Provider onDispose 调用 [dispose] 后置位），
  /// 避免 [load] 在途时 dispose 后仍写已销毁的 [ValueNotifier] 抛 FlutterError。
  bool _disposed = false;

  /// 聊天槽当前加载态（供 UI 遮罩消费，向后兼容现有 UI）。
  ValueNotifier<ModelLoadStatus> get status => _chatStatus;

  /// embedding 槽当前加载态（供语义检索 UI 消费）。
  ValueNotifier<ModelLoadStatus> get embedStatus => _embedStatus;

  /// 加载模型到指定 [slot]：先做 canLoadModel 内存预检，不足则拒绝；
  /// 幂等同 id 不重复加载。
  ///
  /// [model] 目标模型；[slot] 路由到 chat / embedding 通道；
  /// [contextSize] 上下文窗口（token 数，默认 2048）。
  /// 内存不足或文件缺失时抛 [ModelLoadException]，绝不调用通道 load。
  Future<void> load(
    ModelInfo model, {
    required ModelSlot slot,
    int contextSize = 2048,
  }) async {
    final isChat = slot == ModelSlot.chat;
    final status = isChat ? _chatStatus : _embedStatus;
    final channel = isChat ? _channel : _embedChannel;
    // 幂等：同 id 已加载则仅增加引用计数，不重复加载、不改状态。
    if (isChat) {
      if (_chatLoadedId == model.id) {
        _chatRef++;
        return;
      }
    } else {
      if (_embedLoadedId == model.id) {
        _embedRef++;
        return;
      }
    }
    status.value = const ModelLoadStatusLoading();
    _log.info('开始加载模型: id=${model.id} slot=$slot contextSize=$contextSize');
    try {
      // 内存预检前置：先判定可用内存是否足够，避免内存不足时仍先拷贝内置资源。
      // 累加当前模型体积 + 对端槽已加载模型体积（双槽可能同时驻留），
      // 与 OomMonitor 共用 canLoadModel + getAvailableMemoryBytes 原语，
      // 形成「加载门控」与「运行时监控」两条独立 OOM 防线（09-07）。
      final facts = await _detector.detectFacts();
      // OOM 预检用真实可用内存（getAvailableMemoryBytes），而非 detectFacts 的
      // availableMemoryBytes（桌面端后者为物理总内存上界，会令预检恒过，T-09-04-A）。
      final availableBytes = await _detector.getAvailableMemoryBytes();
      final otherSlotSize = isChat ? _embedLoadedSizeBytes : _chatLoadedSizeBytes;
      final requiredBytes = model.sizeBytes + (otherSlotSize ?? 0);
      if (!canLoadModel(
        availableRamBytes: availableBytes,
        modelFileSizeBytes: requiredBytes,
      )) {
        final needMb = (requiredBytes * 1.3 + 200 * 1024 * 1024) / (1024 * 1024);
        final haveMb = availableBytes / (1024 * 1024);
        _log.warning('内存预检不足: 需要 ${needMb.toStringAsFixed(0)}MB 可用 ${haveMb.toStringAsFixed(0)}MB');
        throw ModelLoadException(
          '内存不足：需要约 ${needMb.toStringAsFixed(0)}MB，可用 '
          '${haveMb.toStringAsFixed(0)}MB',
        );
      }
      // 内置模型首启安装：从资源拷贝到本地 models/ 目录（幂等）。
      if (model.isBundled && model.assetPath != null) {
        _log.info('安装内置模型: ${model.assetPath}');
        await _ensureBundled(model);
      }
      final path = await _storage.finalPathFor(model);
      if (!await File(path).exists()) {
        _log.warning('模型文件不存在，拒绝加载: $path');
        throw const ModelLoadException('模型文件不存在，无法加载');
      }
      _log.info('引擎加载模型文件: $path');
      final sw = Stopwatch()..start();
      await channel.load(path, contextSize: contextSize);
      _log.info('引擎加载完成 (${sw.elapsedMilliseconds}ms)');
      if (isChat) {
        _chatLoadedId = model.id;
        _chatLoadedSizeBytes = model.sizeBytes;
        _chatBackend = CapabilityFacts.gpuBackendToString(facts.gpuBackend);
        _chatRef++;
      } else {
        _embedLoadedId = model.id;
        _embedLoadedSizeBytes = model.sizeBytes;
        _embedRef++;
      }
      if (isChat) {
        _log.info(
          '聊天模型加载就绪: id=${model.id} backend=$_chatBackend '
          'size=${(model.sizeBytes / (1024 * 1024)).toStringAsFixed(0)}MB',
        );
      } else {
        // embedding 槽就绪：明确打印启动成功，便于确认语义增强已生效。
        _log.info(
          'Embedding 模型启动成功，语义增强已启用: id=${model.id} '
          'size=${(model.sizeBytes / (1024 * 1024)).toStringAsFixed(0)}MB',
        );
      }
      // 在途加载期间 dispose() 已执行则跳过状态写入（避免写已销毁 ValueNotifier）。
      if (_disposed) return;
      status.value = const ModelLoadStatusReady();
    } catch (e) {
      _log.warning('模型加载失败: $e');
      if (_disposed) return;
      status.value = ModelLoadStatusError('$e');
      rethrow;
    }
  }

  /// 内置模型首启安装：从 [ModelInfo.assetPath] 资源拷贝到本地
  /// `models/{id}.gguf`，存在且大小匹配则跳过（幂等，避免重复拷贝）。
  ///
  /// 仅 [ModelInfo.isBundled] 为 true 时由 [load] 调用；资源经
  /// `rootBundle.load` 读取（24MB 量级一次性拷贝，微秒级开销）。
  Future<void> _ensureBundled(ModelInfo model) async {
    final finalPath = await _storage.finalPathFor(model);
    final file = File(finalPath);
    final dir = file.parent;
    if (!await dir.exists()) await dir.create(recursive: true);
    // 内置资源随包分发、不可变，仅需判断目标文件是否存在即可保证幂等，
    // 避免按 sizeBytes 比对（声明值可能与真实文件字节数存在偏差）导致每次启动重拷。
    if (await file.exists()) return;
    final data = await rootBundle.load(model.assetPath!);
    // ByteData.buffer 可能共享底层 ByteBuffer，必须按 offsetInBytes/lengthInBytes
    // 截取，否则可能写出多余字节或损坏 GGUF 文件。
    await file.writeAsBytes(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
    );
    _log.info('内置模型已安装: $finalPath');
  }

  /// 减少双槽引用计数；各自归零时释放对应原生资源并复位状态。
  void unload() {
    _log.debug('unload 调用: chatRef=$_chatRef embedRef=$_embedRef');
    if (_chatRef > 0) _chatRef--;
    if (_chatRef == 0 && _chatLoadedId != null) {
      unawaited(_channel.dispose());
      _chatLoadedId = null;
      _chatBackend = null;
      _chatLoadedSizeBytes = null;
      _chatStatus.value = const ModelLoadStatusLoading();
    }
    if (_embedRef > 0) _embedRef--;
    if (_embedRef == 0 && _embedLoadedId != null) {
      unawaited(_embedChannel.dispose());
      _embedLoadedId = null;
      _embedLoadedSizeBytes = null;
      _embedStatus.value = const ModelLoadStatusLoading();
    }
  }

  /// 强制卸载（auth 登出调用）：双槽引用计数归零 + dispose + 复位。
  Future<void> forceUnload() async {
    _log.info('forceUnload: 登出强制卸载 chat+embedding 双槽');
    _chatRef = 0;
    _embedRef = 0;
    await _channel.dispose();
    await _embedChannel.dispose();
    _chatLoadedId = null;
    _chatBackend = null;
    _chatLoadedSizeBytes = null;
    _embedLoadedId = null;
    _embedLoadedSizeBytes = null;
    _chatStatus.value = const ModelLoadStatusLoading();
    _embedStatus.value = const ModelLoadStatusLoading();
  }

  /// 仅卸载 chat 槽（模型切换用）：引用计数归零 + dispose chat 通道 + 复位 chat 状态。
  ///
  /// 与 [forceUnload] 不同，[embedding] 槽保持常驻不受影响。供
  /// [ModelProvider.setDefaultModel] 在用户切换默认模型后调用，使下次生成按新默认
  /// 重新加载（[SmartReplyNotifier._ensureChatLoaded] 见到 chat 槽未就绪才触发 load）。
  Future<void> unloadChat() async {
    _chatRef = 0;
    if (_chatLoadedId != null) {
      await _channel.dispose();
    }
    _chatLoadedId = null;
    _chatBackend = null;
    _chatLoadedSizeBytes = null;
    _chatInflight = null;
    _chatStatus.value = const ModelLoadStatusLoading();
    _log.info('chat 槽已卸载（等待按新默认模型重载）');
  }

  /// 流式推理（chat 槽），内部串行化（单推理队列，R-2 缓解）。
  ///
  /// 进入时若已有在途推理则 await 其完成，否则置队列锁，待本流被消费完毕后
  /// 释放锁。delegate 到 [LlmEngineChannel.streamChat]。
  ///
  /// [penalty] 重复惩罚（由 [SmartReplyService] 按业务模式计算后透传）。
  /// [enableThinking] 关闭思考链（默认 false，见 [LlmEngineChannel.streamChat]）。
  /// [grammar] GBNF 受控解码串（[SmartReplyService] 按模式构造），为 null 不启用。
  Stream<String> generateStream(
    List<LlamaChatMessage> history, {
    int maxTokens = 256,
    double temp = 0.4,
    double penalty = 1.1,
    bool enableThinking = false,
    String? grammar,
  }) async* {
    _log.debug('generateStream 开始: history=${history.length} maxTokens=$maxTokens thinking=$enableThinking grammar=${grammar != null}');
    // 调试：打印模型实际接收的渲染后 prompt，确诊 chat template 是否套对
    // （MiniCPM5 弱模型吐乱码时，区分 grammar 退化 vs template 错位）。
    if (kDumpRenderedPrompt) {
      try {
        final rendered = await _channel.renderPrompt(history);
        _log.debug('渲染后 prompt:\n$rendered');
      } catch (e) {
        _log.warning('渲染 prompt 失败（忽略）: $e');
      }
    }
    if (_chatInflight != null) {
      await _chatInflight!.future;
    }
    final completer = Completer<void>();
    _chatInflight = completer;
    try {
      await for (final chunk in _channel.streamChat(
        history,
        maxTokens: maxTokens,
        temp: temp,
        penalty: penalty,
        enableThinking: enableThinking,
        grammar: grammar,
      )) {
        yield chunk;
      }
    } finally {
      _chatInflight = null;
      completer.complete();
      _log.debug('generateStream 结束');
    }
  }

  /// 文本向量化（embedding 槽）：未加载则抛 [ModelLoadException]。
  ///
  /// 内部串行化（与 chat 槽同构的 [ModelSlot.embedding] 串行锁，避免并发
  /// embed 抢占全局取消信号）。
  Future<List<double>> embed(String text, {bool normalize = true}) async {
    if (_embedLoadedId == null) {
      throw const ModelLoadException('embedding 模型未加载');
    }
    _log.debug('embed 开始: chars=${text.length} normalize=$normalize');
    if (_embedInflight != null) {
      await _embedInflight!.future;
    }
    final completer = Completer<void>();
    _embedInflight = completer;
    try {
      return await _embedChannel.embed(text, normalize: normalize);
    } finally {
      _embedInflight = null;
      completer.complete();
    }
  }

  /// 批量文本向量化（embedding 槽）：未加载则抛 [ModelLoadException]。
  ///
  /// 同样经 [ModelSlot.embedding] 串行锁。
  Future<List<List<double>>> embedBatch(
    List<String> texts, {
    bool normalize = true,
  }) async {
    if (_embedLoadedId == null) {
      throw const ModelLoadException('embedding 模型未加载');
    }
    _log.debug('embedBatch 开始: count=${texts.length} normalize=$normalize');
    if (_embedInflight != null) {
      await _embedInflight!.future;
    }
    final completer = Completer<void>();
    _embedInflight = completer;
    try {
      return await _embedChannel.embedBatch(texts, normalize: normalize);
    } finally {
      _embedInflight = null;
      completer.complete();
    }
  }

  /// embedding 槽是否就绪（供 DynamicContextSelector 门控语义增强）。
  bool get embeddingIsReady => _embedChannel.isReady;

  /// 引擎是否已加载聊天模型并就绪。
  bool get isReady => _channel.isReady;

  /// 当前已加载聊天模型的 id（未加载为 null）。
  String? get loadedModelId => _chatLoadedId;

  /// 当前已加载聊天模型的 GPU 后端字符串（如 'metal'/'vulkan'/'cpu'，未加载为 null）。
  String? get loadedBackend => _chatBackend;

  /// 释放资源（Provider onDispose 调用）：关闭双槽状态器并 dispose 已加载通道。
  void dispose() {
    _disposed = true;
    if (_chatLoadedId != null) {
      unawaited(_channel.dispose());
    }
    if (_embedLoadedId != null) {
      unawaited(_embedChannel.dispose());
    }
    _chatLoadedId = null;
    _embedLoadedId = null;
    _chatStatus.dispose();
    _embedStatus.dispose();
  }
}
