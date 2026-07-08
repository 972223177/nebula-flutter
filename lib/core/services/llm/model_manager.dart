import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:llamadart/llamadart.dart';

import '../../../core/utils/nebula_logger.dart';
import '../platform_capability/platform_capability_detector.dart';
import '../../../features/model_management/data/models/model_info.dart';
import '../../../features/model_management/data/repositories/model_storage_repository.dart';
import 'llm_engine_channel.dart';
import 'llm_memory_gate.dart';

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
/// [forceUnload]（auth 登出）。依赖抽象 [LlmEngineChannel] 与
/// [PlatformCapabilityDetector]，便于 Fake 注入（不依赖真实模型）。
///
/// 设计要点：
/// - lazy load：首次推理/聊天页触发，ModelSetupPage 不主动加载。
/// - 单推理队列：因 [LlmEngineChannel] 的取消是全局性的，同一时刻仅一条
///   推理在跑，新请求 await 前一条流结束（R-2 缓解）。
/// - 引用计数：load 幂等（同 id 不重复 load，仅 ++），计数归零才 dispose。
class ModelManager {
  static final _log = NebulaLogger('ModelManager');

  /// 构造注入三个抽象依赖（均可 Fake）：
  /// [channel] 推理通道、[detector] 平台能力、[storage] 模型存储。
  ModelManager(this._channel, this._detector, this._storage);

  final LlmEngineChannel _channel;
  final PlatformCapabilityDetector _detector;
  final ModelStorageRepository _storage;

  final ValueNotifier<ModelLoadStatus> _status =
      ValueNotifier(const ModelLoadStatusLoading());

  /// 当前加载态（供 UI 遮罩消费）。
  ValueNotifier<ModelLoadStatus> get status => _status;

  int _refCount = 0;
  String? _loadedId;
  Completer<void>? _inflight;

  /// 加载模型：先做 canLoadModel 内存预检，不足则拒绝；幂等同 id 不重复加载。
  ///
  /// [model] 目标模型；[contextSize] 上下文窗口（token 数，默认 2048）。
  /// 内存不足或文件缺失时抛 [ModelLoadException]，绝不调用 [LlmEngineChannel.load]。
  Future<void> load(ModelInfo model, {int contextSize = 2048}) async {
    // 幂等：同 id 已加载则仅增加引用计数，不重复加载、不改状态。
    if (_loadedId == model.id) {
      _refCount++;
      return;
    }
    _status.value = const ModelLoadStatusLoading();
    try {
      final facts = await _detector.detectFacts();
      final path = await _storage.finalPathFor(model);
      if (!await File(path).exists()) {
        _log.warning('模型文件不存在，拒绝加载: $path');
        throw const ModelLoadException('模型文件不存在，无法加载');
      }
      if (!canLoadModel(
        availableRamBytes: facts.availableMemoryBytes,
        modelFileSizeBytes: model.sizeBytes,
      )) {
        throw const ModelLoadException('内存不足，无法加载该模型');
      }
      await _channel.load(path, contextSize: contextSize);
      _loadedId = model.id;
      _refCount++;
      _status.value = const ModelLoadStatusReady();
    } catch (e) {
      _log.warning('模型加载失败: $e');
      _status.value = ModelLoadStatusError('$e');
      rethrow;
    }
  }

  /// 减少引用计数；归零时释放原生资源并复位状态。
  void unload() {
    if (_refCount > 0) _refCount--;
    if (_refCount == 0) {
      unawaited(_channel.dispose());
      _loadedId = null;
      _status.value = const ModelLoadStatusLoading();
    }
  }

  /// 强制卸载（auth 登出调用）：引用计数归零 + dispose + 复位。
  Future<void> forceUnload() async {
    _refCount = 0;
    await _channel.dispose();
    _loadedId = null;
    _status.value = const ModelLoadStatusLoading();
  }

  /// 流式推理，内部串行化（单推理队列，R-2 缓解）。
  ///
  /// 进入时若已有在途推理则 await 其完成，否则置队列锁，待本流被消费完毕后
  /// 释放锁。delegate 到 [LlmEngineChannel.streamChat]。
  Stream<String> generateStream(
    List<LlamaChatMessage> history, {
    int maxTokens = 256,
    double temp = 0.4,
  }) async* {
    if (_inflight != null) {
      await _inflight!.future;
    }
    final completer = Completer<void>();
    _inflight = completer;
    try {
      await for (final chunk in _channel.streamChat(
        history,
        maxTokens: maxTokens,
        temp: temp,
      )) {
        yield chunk;
      }
    } finally {
      _inflight = null;
      completer.complete();
    }
  }

  /// 引擎是否已加载模型并就绪。
  bool get isReady => _channel.isReady;

  /// 当前已加载模型的 id（未加载为 null）。
  String? get loadedModelId => _loadedId;

  /// 释放资源（Provider onDispose 调用）：关闭状态器并 dispose 引擎。
  void dispose() {
    if (_loadedId != null) {
      unawaited(_channel.dispose());
      _loadedId = null;
    }
    _status.dispose();
  }
}
