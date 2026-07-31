import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:llamadart/llamadart.dart';

import 'package:nebula_flutter/core/utils/ai_smart_reply_log.dart';
import 'package:nebula_flutter/core/services/platform_capability/platform_capability_detector.dart';
import 'package:nebula_flutter/core/services/llm/model_info.dart';
import 'package:nebula_flutter/features/model_management/data/repositories/model_storage_repository.dart';
import 'package:nebula_flutter/core/services/llm/llm_engine_channel.dart';
import 'package:nebula_flutter/core/services/llm/llm_memory_gate.dart';
import 'package:nebula_flutter/core/services/llm/runtime/llm_model_controller.dart';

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
class ModelManager implements LlmModelController {
  static final _log = const AiSmartReplyLog('ModelManager');

  /// 是否仍有已加载且未释放的原生引擎（chat/embedding 任一槽）。
  ///
  /// 供进程退出前的「终止清理」握手（main.dart 的 MethodChannel）判定是否需要
  /// dispose 原生引擎：仅当仍有存活引擎（Metal 设备全局注册表残留资源集）时才需
  /// 清理，避免 llama.cpp 静态析构在退出时命中 `GGML_ASSERT([rsets->data count] == 0)`
  /// 触发 SIGABRT（上游 llama.cpp#17869）。
  ///
  /// 该标志随各卸载路径精确翻转：任一槽加载成功置 true；[unload]/[unloadChat]/
  /// [forceUnload]/[dispose] 将对应引擎释放后置 false（全部释放则 false）。
  /// 关键约束：llamadart 的 `LlamaEngine.dispose()` 不会清空 `_sendPort`，已退出的
  /// worker isolate 再次 dispose 会挂在 `rp.first`；故退出清理只能调用一次，必须靠
  /// 此标志避免重复 dispose 导致退出握手永不回复、应用悬挂。
  static bool didLoadModel = false;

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
  GpuBackend? _chatBackend;
  int? _chatLoadedSizeBytes;
  Completer<void>? _chatInflight;
  /// 在途加载完成信号，供 [whenChatReady] 复用（替代 30s 轮询等待其他模块加载）。
  Completer<void>? _chatLoadCompleter;
  /// 当前推理的底层流订阅（用于外部取消，如面板关闭时停止原生推理）。
  StreamSubscription<String>? _chatSub;
  /// 当前推理的 StreamController（用于外部关闭以通知上游 await for 结束）。
  StreamController<String>? _chatController;
  /// 外部取消请求标志（面板关闭 / Notifier.cancel 置位）。
  ///
  /// [_startStreamChat] 在「等待前一条推理完成」的 await 之后检查此标志，
  /// 若已被取消则放弃启动新原生推理，避免孤立流在 30s 超时抛出未被订阅消费的
  /// [TimeoutException]（Bug #generateStream-cancel-timeout）。
  bool _chatCancelRequested = false;

  // ---- embedding 槽 ----
  final ValueNotifier<ModelLoadStatus> _embedStatus =
      ValueNotifier(const ModelLoadStatusLoading());
  int _embedRef = 0;
  String? _embedLoadedId;
  int? _embedLoadedSizeBytes;
  Completer<void>? _embedInflight;
  /// 在途加载完成信号（embedding 槽），语义同 [_chatLoadCompleter]。
  Completer<void>? _embedLoadCompleter;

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
  @override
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
    // 标记在途加载：供 [whenChatReady] 复用，使并发等待方直接 await 本加载，
    // 而非轮询 [status]（默认态即 [ModelLoadStatusLoading]，轮询会空转最多 30s）。
    final loadCompleter = Completer<void>();
    if (isChat) {
      _chatLoadCompleter = loadCompleter;
    } else {
      _embedLoadCompleter = loadCompleter;
    }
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
      // 加载后回写引擎真实选中的后端：真实优先，获取不到时回退到能力预测值
      // facts.gpuBackend（修正此前恒用预测值、桌面误显 auto 的偏差）。
      final actualBackend = channel.loadedBackend;
      if (isChat) {
        _chatLoadedId = model.id;
        _chatLoadedSizeBytes = model.sizeBytes;
        _chatBackend = actualBackend ?? facts.gpuBackend;
        _chatRef++;
      } else {
        _embedLoadedId = model.id;
        _embedLoadedSizeBytes = model.sizeBytes;
        _embedRef++;
      }
      // 任一槽加载成功即置位：退出清理需 dispose 原生引擎，避免 llama.cpp
      // Metal 设备全局注册表残留资源集在进程退出时触发 GGML_ASSERT 崩溃。
      didLoadModel = true;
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
      if (_disposed) {
        // 仍须完成在途信号，避免等待方永久挂起。
        loadCompleter.complete();
        return;
      }
      status.value = const ModelLoadStatusReady();
      // 加载完成：清空在途标记并通知等待方。
      if (isChat) {
        _chatLoadCompleter = null;
      } else {
        _embedLoadCompleter = null;
      }
      loadCompleter.complete();
    } catch (e) {
      _log.warning('模型加载失败: $e');
      if (_disposed) {
        // 失败且已 dispose：仍完成在途信号（正常完成，等待方重新判定 isReady），
        // 不抛错以避免无人监听时成为未捕获异步异常。
        loadCompleter.complete();
        return;
      }
      status.value = ModelLoadStatusError('$e');
      if (isChat) {
        _chatLoadCompleter = null;
      } else {
        _embedLoadCompleter = null;
      }
      // 正常完成（非 completeError）：等待方重新判定 isReady 决定自行加载，
      // 同时避免无人监听时产生未捕获异步异常。
      loadCompleter.complete();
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
  @override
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
    // 卸载后仍有存活引擎才需退出清理；双槽皆空则无需（避免重复 dispose 悬挂）。
    didLoadModel = _chatLoadedId != null || _embedLoadedId != null;
  }

  /// 仅卸载指定 [slot]（单槽语义）：只递减该槽引用计数，归零才释放其原生资源，
  /// 不影响对端槽。对称于 [unload] 的双槽递减，供 [LocalLlmResourceManager] 仅
  /// 释放其激活槽位（F-03 修复）。采用递减语义（非硬清零）以兼容共享单例场景：
  /// 若对端槽仍被外部引用持有，本方法不会误释放它。
  @override
  void unloadSlot(ModelSlot slot) {
    if (slot == ModelSlot.chat) {
      if (_chatRef > 0) _chatRef--;
      if (_chatRef == 0 && _chatLoadedId != null) {
        unawaited(_channel.dispose());
        _chatLoadedId = null;
        _chatBackend = null;
        _chatLoadedSizeBytes = null;
        _chatStatus.value = const ModelLoadStatusLoading();
      }
    } else {
      if (_embedRef > 0) _embedRef--;
      if (_embedRef == 0 && _embedLoadedId != null) {
        unawaited(_embedChannel.dispose());
        _embedLoadedId = null;
        _embedLoadedSizeBytes = null;
        _embedStatus.value = const ModelLoadStatusLoading();
      }
    }
    didLoadModel = _chatLoadedId != null || _embedLoadedId != null;
  }

  /// 强制卸载（auth 登出 / 进程退出清理调用）：双槽引用计数归零 + dispose + 复位。
  ///
  /// 按各槽加载态守卫 dispose：若某槽已通过 [unloadChat]/[unload] 提前释放
  /// （如切换默认模型只卸 chat 而保留 embedding），则该槽 `id` 已置空，此处跳过其
  /// dispose，避免对**已退出 worker isolate** 的引擎再次 `LlamaEngine.dispose()`
  /// 挂在 `rp.first` 导致进程悬挂（llamadart 不会清空 `_sendPort`）。
  Future<void> forceUnload() async {
    _log.info('forceUnload: 登出强制卸载 chat+embedding 双槽');
    _chatRef = 0;
    _embedRef = 0;
    if (_chatLoadedId != null) {
      await _channel.dispose();
    }
    if (_embedLoadedId != null) {
      await _embedChannel.dispose();
    }
    _chatLoadedId = null;
    _chatBackend = null;
    _chatLoadedSizeBytes = null;
    _chatInflight = null;
    _chatLoadCompleter = null;
    _chatSub = null;
    _chatController = null;
    _chatCancelRequested = true;
    _embedLoadedId = null;
    _embedLoadedSizeBytes = null;
    _embedLoadCompleter = null;
    _chatStatus.value = const ModelLoadStatusLoading();
    // 双槽已强制释放：退出清理无需再次 dispose（防重复 dispose 悬挂）。
    didLoadModel = false;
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
    _chatLoadCompleter = null;
    _chatSub = null;
    _chatController = null;
    _chatCancelRequested = true;
    _chatStatus.value = const ModelLoadStatusLoading();
    // embedding 槽仍可能常驻：仅当其也卸载时退出清理才无需再 dispose。
    didLoadModel = _embedLoadedId != null;
    _log.info('chat 槽已卸载（等待按新默认模型重载）');
  }

  /// 流式推理（chat 槽），内部串行化（单推理队列，R-2 缓解）。
  ///
  /// 进入时若已有在途推理则 await 其完成，否则置队列锁，待本流被消费完毕后
  /// 释放锁。delegate 到 [LlmEngineChannel.streamChat]。
  ///
  /// ⚠️ 跨模块共享：本 [ModelManager] 为全局单例，AI 助手
  /// （[AiAssistantNotifier]）与智能回复（[SmartReplyNotifier]）共用**同一条**
  /// chat 推理队列。两者若同时发起聊天推理，后到者会被迫 await 前者完成，
  /// 表现为一方「生成卡住」。调用方 UI 应避免同时触发两条聊天生成
  /// （例如不要在智能回复流式输出未结束时跳转 AI 助手并立即发送）。
  ///
  /// 使用 [StreamController] 而非 `async*` 以支持外部取消：当面板关闭时，
  /// [cancelChat] 可直接取消底层订阅，避免 `.timeout(30s)` 在取消后仍触发
  /// （Bug #generateStream-cancel-timeout）。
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
  }) {
    _log.debug('generateStream 开始: history=${history.length} maxTokens=$maxTokens thinking=$enableThinking grammar=${grammar != null}');
    // 调试：打印模型实际接收的渲染后 prompt，确诊 chat template 是否套对
    // （MiniCPM5 弱模型吐乱码时，区分 grammar 退化 vs template 错位）。
    if (kDumpRenderedPrompt) {
      _dumpRenderedPrompt(history);
    }
    final controller = StreamController<String>();
    _chatController = controller;
    // 新一轮生成：清掉上一次的外部取消请求，避免误伤本次生成。
    _chatCancelRequested = false;
    // 串行化异步启动推理，不 block 调用方。
    // 注：底层原生推理的取消统一由 [cancelChat]（Notifier.cancel /
    // SmartReplyService.cancel 显式调用）负责，不挂 controller.onCancel——
    // 否则监听自然结束时（如 toList 退订）也会误触发取消并污染下一条串行生成。
    unawaited(_startStreamChat(
      controller, history,
      maxTokens: maxTokens,
      temp: temp,
      penalty: penalty,
      enableThinking: enableThinking,
      grammar: grammar,
    ));
    return controller.stream;
  }

  /// 异步启动流式推理（内部串行化，单推理队列）。
  ///
  /// 等待前一条推理完成 → 监听 [LlmEngineChannel.streamChat] →
  /// 将 chunk 转发到 [controller]；流结束或出错时释放串行锁。
  ///
  /// 外部取消通过 [cancelChat] 路径触发，直接停止底层订阅并关闭 controller。  
  Future<void> _startStreamChat(
    StreamController<String> controller,
    List<LlamaChatMessage> history, {
    required int maxTokens,
    required double temp,
    required double penalty,
    required bool enableThinking,
    String? grammar,
  }) async {
    final completer = Completer<void>();
    // 串行化：等待前一条推理完成（锁在真正启动原生推理后才置位）。
    if (_chatInflight != null && !_chatInflight!.isCompleted) {
      await _chatInflight!.future;
    }
    // 竞态防护：等待期间若已被外部取消（面板关闭 / Notifier.cancel），
    // 切勿再启动新的原生推理——否则孤立流会在 30s 超时抛出未被订阅消费的
    // TimeoutException，导致未捕获异常（Bug #generateStream-cancel-timeout）。
    if (_chatCancelRequested || _disposed) {
      _log.debug('generateStream: 等待期间已被取消，放弃启动原生推理');
      if (!completer.isCompleted) completer.complete();
      return;
    }
    _chatInflight = completer;

    try {
      _chatSub = _channel.streamChat(
        history,
        maxTokens: maxTokens,
        temp: temp,
        penalty: penalty,
        enableThinking: enableThinking,
        grammar: grammar,
      ).listen(
        (chunk) {
          if (!controller.isClosed) controller.add(chunk);
        },
        onError: (e, st) {
          _finishChat(completer);
          if (!controller.isClosed) controller.addError(e, st);
        },
        onDone: () {
          _finishChat(completer);
          if (!controller.isClosed) controller.close();
        },
      );
    } catch (e, st) {
      _finishChat(completer);
      if (!controller.isClosed) {
        controller.addError(e, st);
      }
    }
  }

  /// 清理当前推理的串行锁与订阅引用（正常结束路径）。
  void _finishChat(Completer<void> completer) {
    _chatSub = null;
    _chatController = null;
    _chatInflight = null;
    if (!completer.isCompleted) completer.complete();
  }

  /// 外部取消当前正在进行的推理（由 [SmartReplyService.cancel] / Notifier 调用）。
  ///
  /// 取消底层订阅 → 释放串行锁 → 关闭 StreamController 通知上游 await for 结束，
  /// 防止面板关闭后 `.timeout(30s)` 仍触发 [TimeoutException]。
  void cancelChat() {
    _log.debug('cancelChat: 外部取消当前推理');
    _chatCancelRequested = true;
    _chatSub?.cancel();
    _chatSub = null;
    final controller = _chatController;
    _chatController = null;
    // 释放串行锁：完成在途（或等待中）的完成信号，让挂起的串行化 await 退出，
    // 避免第二条生成卡在 await _chatInflight 永久挂起。
    final inflight = _chatInflight;
    _chatInflight = null;
    if (inflight != null && !inflight.isCompleted) inflight.complete();
    if (controller != null && !controller.isClosed) {
      controller.close();
    }
  }

  /// 调试辅助：异步渲染 prompt 并打印（独立方法，避免阻塞 Controller 设置）。
  Future<void> _dumpRenderedPrompt(List<LlamaChatMessage> history) async {
    try {
      final rendered = await _channel.renderPrompt(history);
      _log.debug('渲染后 prompt:\n$rendered');
    } catch (e) {
      _log.warning('渲染 prompt 失败（忽略）: $e');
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
  @override
  bool get isReady => _channel.isReady;

  /// 等待 chat 槽进入可用态（就绪或失败），供多模块并发触发加载时，
  /// 后到者直接复用先到者的加载过程，而非轮询 [status]（默认态即
  /// [ModelLoadStatusLoading]，轮询会空转最多 30s）。
  ///
  /// - 已就绪：[Future.value] 立即返回；
  /// - 有未完成的在途加载：返回该加载的 [Completer.future]，随其成功/失败一并完成；
  /// - 空闲未加载（默认态）：立即返回，交由调用方自行 [load]。
  ///
  /// 在途加载失败时**不向外抛错**（内部吞掉），由调用方重新判定 [isReady] 决定
  /// 是否自行加载，与原轮询 `break` 后 fall-through 语义一致。
  Future<void> whenChatReady() async {
    if (isReady) return;
    final c = _chatLoadCompleter;
    if (c != null && !c.isCompleted) {
      // 复用先到者的加载；[load] 总是正常完成本 completer（失败亦如此），
      // 等待方返回后自行重新判定 [isReady]。
      await c.future;
    }
  }

  /// 等待 embedding 槽进入可用态，语义同 [whenChatReady]（供并发加载复用，
  /// 避免轮询 [embedStatus]）。失败同样不向外抛，由调用方重新判定 [embeddingIsReady]。
  Future<void> whenEmbedReady() async {
    if (embeddingIsReady) return;
    final c = _embedLoadCompleter;
    if (c != null && !c.isCompleted) {
      await c.future;
    }
  }

  /// 当前已加载聊天模型的 id（未加载为 null）。
  String? get loadedModelId => _chatLoadedId;

  /// 当前已加载聊天模型的真实运行后端（如 metal/vulkan/cpu），未加载为 null。
  /// 由 [load] 在加载完成后据引擎实际选中后端回写，比能力探测预测值更准。
  GpuBackend? get loadedBackend => _chatBackend;

  /// 释放资源（Provider onDispose 调用）：关闭双槽状态器并 dispose 已加载通道。
  void dispose() {
    _disposed = true;
    // 资源已释放：后续进程退出无需再走终止清理握手。
    didLoadModel = false;
    if (_chatLoadedId != null) {
      unawaited(_channel.dispose());
    }
    if (_embedLoadedId != null) {
      unawaited(_embedChannel.dispose());
    }
    _chatLoadedId = null;
    _embedLoadedId = null;
    _chatInflight = null;
    _chatSub = null;
    _chatController = null;
    _chatCancelRequested = true;
    _chatStatus.dispose();
    _embedStatus.dispose();
  }
}
