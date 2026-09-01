import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/services/llm/llm_memory_gate.dart';
import 'package:nebula_flutter/core/services/llm/llm_providers.dart';
import 'package:nebula_flutter/core/services/platform_capability/platform_capability_detector.dart';
import 'package:nebula_flutter/features/model_management/data/models/model_info.dart';
import 'package:nebula_flutter/features/model_management/data/repositories/model_download_repository.dart';
import 'package:nebula_flutter/features/model_management/data/repositories/model_scanner.dart'
    show modelScanNotifierProvider;
import 'package:nebula_flutter/core/services/llm/model_storage_repository.dart';
import 'package:nebula_flutter/features/model_management/providers/model_provider.dart';

/// 模型下载状态（密封态，UI 用 switch 穷尽处理）。
sealed class DownloadStatus {
  const DownloadStatus();
}

/// 空闲态（未开始 / 已取消 / 已下载完成）。
final class DownloadStatusIdle extends DownloadStatus {
  const DownloadStatusIdle();
}

/// 下载中：实时进度。
final class DownloadStatusDownloading extends DownloadStatus {
  /// 进度百分比 0.0 ~ 1.0。
  final double percent;

  /// 已接收字节。
  final int received;

  /// 总字节。
  final int total;

  /// 速度（字节/秒）。
  final double speedBps;

  /// 预估剩余秒数。
  final int etaSec;

  const DownloadStatusDownloading({
    required this.percent,
    required this.received,
    required this.total,
    required this.speedBps,
    required this.etaSec,
  });
}

/// 暂停态。
final class DownloadStatusPaused extends DownloadStatus {
  /// 已下载字节。
  final int downloaded;

  /// 总字节。
  final int total;

  const DownloadStatusPaused({required this.downloaded, required this.total});
}

/// 校验中（下载完成 → SHA256 校验）。
final class DownloadStatusVerifying extends DownloadStatus {
  const DownloadStatusVerifying();
}

/// 去重命中（已存在相同模型，跳过下载）。
final class DownloadStatusSkipped extends DownloadStatus {
  const DownloadStatusSkipped();
}

/// 错误态。
final class DownloadStatusError extends DownloadStatus {
  /// 错误描述。
  final String detail;

  /// 磁盘空间不足时携带所需 GB（MODEL-01，供 Dialog 展示「需要 X GB」）。
  final double? neededGb;

  /// 磁盘空间不足时携带可用 GB（MODEL-01，供 Dialog 展示「可用 Y GB」）。
  final double? availableGb;

  const DownloadStatusError(
    this.detail, {
    this.neededGb,
    this.availableGb,
  });
}

/// 取消态（仓库层非用户主动取消的兜底态）。
///
/// 注意：用户主动 [cancel] 会删除 .part 并转 [DownloadStatusIdle]，
/// 不会走到此态；本态仅由 [_onCanceled] 在既非用户取消、也非暂停时返回，
/// 属防御性兜底，UI 当前按 idle 处理。**取消不保留 .part，无法续传**
/// （续传语义由 [DownloadStatusPaused] 承载）。
final class DownloadStatusCanceled extends DownloadStatus {
  const DownloadStatusCanceled();
}

/// 已下载完成（落盘 + 已刷新已下载列表），终态。
final class DownloadStatusDownloaded extends DownloadStatus {
  const DownloadStatusDownloaded();
}

/// 模型下载仓库 Provider（无参构造，懒加载目录）。
final modelDownloadRepositoryProvider = Provider<ModelDownloadRepository>(
  (ref) => ModelDownloadRepository(),
);

/// 每模型下载状态机（family 参数 = modelId），驱动 ModelDownloadCard。
///
/// 封装 08-01 下载仓库 + 08-02 校验 + 08-03 磁盘预检，向 UI 暴露
/// [DownloadStatus] 密封态。取消/暂停基于 [CancelToken]，下载完成后转校验
/// 并落盘，再通知 [ModelProvider] 刷新已下载列表。
class ModelDownloadNotifier extends Notifier<DownloadStatus> {
  /// 构造注入 family 参数（Riverpod 3.x：家族参数经构造函数传入，而非 build 参数）。
  ModelDownloadNotifier(this.modelId);

  /// 当前下载模型 id（family 参数）。
  final String modelId;

  late final ModelDownloadRepository _repo;
  late final ModelStorageRepository _storage;
  late final PlatformCapabilityDetector _detector;
  late final ModelInfo _model;

  CancelToken? _currentToken;
  bool _paused = false;
  bool _userCanceled = false;
  int _lastReceived = 0;
  int _lastTotal = 0;

  @override
  DownloadStatus build() {
    _repo = ref.watch(modelDownloadRepositoryProvider);
    _storage = ref.watch(modelStorageRepositoryProvider);
    _detector = ref.watch(platformCapabilityDetectorProvider);
    _model = modelInfoById(modelId);
    _paused = false;
    _userCanceled = false;
    _lastReceived = 0;
    _lastTotal = _model.sizeBytes;

    // 已落盘则直接置为「已下载完成」（异步检查，build 同步返回 idle）。
    unawaited(_checkAlreadyDownloaded());
    return const DownloadStatusIdle();
  }

  /// 进入卡片时探测模型是否已落盘。
  ///
  /// 以「文件是否存在」为准（[ModelStorageRepository.isModelDownloaded]），与聊天页
  /// 判断可用性所用的 [listDownloadedModelIds] 完全同口径——修复此前用 [isDuplicate]
  /// 精确大小校验导致「已下载却显示需下载」的假阴性（[ModelInfo.sizeBytes] 为估算值，
  /// 实际 GGUF 大小几乎不可能相等）。
  Future<void> _checkAlreadyDownloaded() async {
    if (await _storage.isModelDownloaded(_model)) {
      state = const DownloadStatusDownloaded();
    }
  }

  /// 开始下载（或断点续传）：预检空间 → 监听进度 → 校验落盘。
  Future<void> start() async {
    _userCanceled = false;
    _paused = false;

    // 已落盘（与卡片初始态同口径）：无需重复下载，直接置为已下载完成。
    if (await _storage.isModelDownloaded(_model)) {
      state = const DownloadStatusDownloaded();
      return;
    }

    // 磁盘空间预检（MODEL-02）：可用需 ≥ 所需 × 1.2（按 models 目录所在卷）。
    // 先确保目标目录存在，以获得准确的路径所在卷的磁盘空间信息；
    // 整段纳入 try，避免目录创建/查询异常直接逃逸出 start()。
    try {
      final modelsDir = await _repo.ensureModelsDirectory();
      final free = await _detector.getFreeDiskBytes(modelsDir.path);
      if (!isDiskSpaceSufficient(free, _model.sizeBytes)) {
        state = DownloadStatusError(
          '磁盘空间不足，无法下载该模型',
          neededGb: _model.sizeBytes / (1024 * 1024 * 1024),
          availableGb: free / (1024 * 1024 * 1024),
        );
        return;
      }
    } on Object catch (e) {
      state = DownloadStatusError('磁盘空间预检失败：$e');
      return;
    }

    // RAM 预检（P0-4）：下载即意味着要加载运行，内存不足应提前拦截，
    // 避免「浪费下载 + 必然无法加载」。复用加载门控原语 canLoadModel，
    // 口径与 ModelManager.load 完全一致（modelSize*1.3 + 200MB）。
    try {
      final availableRam = await _detector.getAvailableMemoryBytes();
      if (!canLoadModel(
        availableRamBytes: availableRam,
        modelFileSizeBytes: _model.sizeBytes,
      )) {
        final neededMb = requiredMemoryBytes(_model.sizeBytes) / (1024 * 1024);
        final haveMb = availableRam / (1024 * 1024);
        state = DownloadStatusError(
          '运行内存不足，下载后也可能无法加载该模型'
          '（需要 ${neededMb.toStringAsFixed(0)}MB，可用 '
          '${haveMb.toStringAsFixed(0)}MB）',
        );
        return;
      }
    } on Object catch (e) {
      // 内存采集不可用时放行下载（不阻塞正常用户），真正的安全性由
      // ModelManager.load 的 canLoadModel 门控兜底。
      debugPrint('RAM 预检不可用，放行下载: $e');
    }

    final token = CancelToken();
    _currentToken = token;

    DownloadStatus last = const DownloadStatusIdle();
    try {
      await for (final p in _repo.start(_model, cancelToken: token)) {
        if (p is Downloading) {
          _lastReceived = p.receivedBytes;
          _lastTotal = p.totalBytes;
        }
        final s = _mapProgress(p);
        last = s;
        state = s;
      }
    } on Object catch (e) {
      last = DownloadStatusError(e.toString());
      state = last;
    }

    // 取消 / 错误已结束，无需校验。
    if (_userCanceled) {
      _userCanceled = false;
      return;
    }
    if (last is DownloadStatusCanceled || last is DownloadStatusError) return;

    // 暂停态不应校验落盘（M-3）：pause() 取消 token 后若 repository 以
    // DownloadStatusPaused 事件终结流（部分下载的 .part），则 last 既非
    // Canceled 也非 Error，会误入校验分支导致 SHA256 失败/误判。此处短路拦截。
    // 注：当前 ModelDownloadRepository 取消时发 Canceled（映射为 Paused），
    // 但此为防御性兜底，不破坏正常下载完成→校验主链路。
    if (last is DownloadStatusPaused) return;

    // 下载完成 → SHA256 校验落盘。
    state = const DownloadStatusVerifying();
    try {
      final partPath = await _repo.partPathFor(_model);
      await _storage.verifyAndFinalize(_model, partPath);
      ref.read(modelProviderProvider.notifier).refreshDownloadedIds();
      // 2026-09-01 根治「首次下载后误报未下载」：扫描状态须与目录同步刷新——
      // 刚装 App 时模型设置页已把空目录扫成 Done([])，若下载后不重扫，进入
      // AI 助手页会读到过期 Done 而误判「模型未下载」（loader 另有重扫兜底）。
      // 同步触发 scan：Done 后 modelProvider 的 listen 会再 refreshDownloadedIds
      //（幂等，无副作用）。
      unawaited(ref.read(modelScanNotifierProvider.notifier).scan());
      state = const DownloadStatusDownloaded();
    } on ModelLoadException {
      state = const DownloadStatusError('SHA256 校验失败（文件可能被篡改）');
    } on Object catch (e) {
      state = DownloadStatusError(e.toString());
    }
  }

  DownloadStatus _mapProgress(DownloadProgress p) => switch (p) {
        Idle() => const DownloadStatusIdle(),
        Downloading(
          :final percent,
          :final receivedBytes,
          :final totalBytes,
          :final speedBps,
          :final etaSec
        ) =>
          DownloadStatusDownloading(
            percent: percent,
            received: receivedBytes,
            total: totalBytes,
            speedBps: speedBps,
            etaSec: etaSec,
          ),
        Paused(:final downloadedBytes, :final totalBytes) =>
          DownloadStatusPaused(
            downloaded: downloadedBytes,
            total: totalBytes,
          ),
        DownloadError(:final detail) => DownloadStatusError(detail),
        Canceled() => _onCanceled(),
      };

  DownloadStatus _onCanceled() {
    if (_userCanceled) return const DownloadStatusIdle();
    if (_paused) {
      return DownloadStatusPaused(downloaded: _lastReceived, total: _lastTotal);
    }
    return const DownloadStatusCanceled();
  }

  /// 暂停：取消 token，状态转 paused（保留 .part 供续传）。
  void pause() {
    _paused = true;
    _currentToken?.cancel();
    state = DownloadStatusPaused(downloaded: _lastReceived, total: _lastTotal);
  }

  /// 恢复下载（续传）。
  Future<void> resume() async {
    _paused = false;
    await start();
  }

  /// 取消：取消 token + 删除 .part + 清续传偏移，复位 idle。
  Future<void> cancel() async {
    _userCanceled = true;
    _paused = false;
    _currentToken?.cancel();
    final partPath = await _repo.partPathFor(_model);
    final part = File(partPath);
    if (await part.exists()) await part.delete();
    // 同步清除 SharedPreferences 残留的续传偏移，避免留下无用记录
    // （下次即便同 id 重下也从头开始，与「取消即放弃」语义一致）。
    await _repo.clearResume(modelId);
    state = const DownloadStatusIdle();
  }

  /// 重试：复位后重新开始。
  Future<void> retry() async {
    state = const DownloadStatusIdle();
    await start();
  }
}

/// 模型下载 Notifier Provider（family，参数 = modelId）。
final modelDownloadNotifierProvider =
    NotifierProvider.family<ModelDownloadNotifier, DownloadStatus, String>(
  ModelDownloadNotifier.new,
);
