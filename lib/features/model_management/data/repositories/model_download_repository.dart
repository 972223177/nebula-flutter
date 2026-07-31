import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:nebula_flutter/core/utils/nebula_logger.dart';
import 'package:nebula_flutter/features/model_management/data/models/model_info.dart';

/// 日志器（模块标识）。
final _log = const NebulaLogger('ModelDownloadRepository');

/// 下载进度密封态。
///
/// 业务层（[ModelDownloadNotifier] / [ModelDownloadCard]）用 `switch` 穷尽处理，
/// 不可漏掉新态。
sealed class DownloadProgress {
  const DownloadProgress();
}

/// 空闲态（尚未开始）。
final class Idle extends DownloadProgress {
  const Idle();
}

/// 下载中态：实时暴露百分比、已收字节、总字节、速度（B/s）、ETA（秒）。
final class Downloading extends DownloadProgress {
  /// 进度百分比 0.0 ~ 1.0。
  final double percent;

  /// 已接收字节数（含续传起点）。
  final int receivedBytes;

  /// 文件总字节数。
  final int totalBytes;

  /// 实时下载速度（字节/秒），滑动窗口均值。
  final double speedBps;

  /// 预估剩余时间（秒）。
  final int etaSec;

  const Downloading({
    required this.percent,
    required this.receivedBytes,
    required this.totalBytes,
    required this.speedBps,
    required this.etaSec,
  });
}

/// 暂停态：记录已下载与总字节（供 UI 恢复提示）。
final class Paused extends DownloadProgress {
  /// 已下载字节数。
  final int downloadedBytes;

  /// 总字节数。
  final int totalBytes;

  const Paused(this.downloadedBytes, this.totalBytes);
}

/// 错误态（error）：暴露底层细节供 UI 展示「手动重试」。
final class DownloadError extends DownloadProgress {
  /// 错误描述。
  final String detail;

  const DownloadError(this.detail);
}

/// 取消态：保留 `.part` 文件，可稍后续传。
final class Canceled extends DownloadProgress {
  const Canceled();
}

/// 下载前磁盘空间预检（MODEL-02）。
///
/// 可用字节需 ≥ 所需字节 × 1.2，留出余量覆盖 TOCTOU 与写入抖动。
/// 返回 false 时调用方应弹「需要 X GB，可用 Y GB」并禁止发起下载。
bool isDiskSpaceSufficient(int freeBytes, int requiredBytes) =>
    freeBytes >= requiredBytes * 1.2;

/// 续传偏移持久化结构（SharedPreferences JSON）。
class _ResumeInfo {
  const _ResumeInfo({
    required this.url,
    required this.downloadedBytes,
    required this.totalBytes,
    required this.tempPath,
  });

  factory _ResumeInfo.fromJson(String json) {
    final m = jsonDecode(json) as Map<String, dynamic>;
    return _ResumeInfo(
      url: m['url'] as String,
      downloadedBytes: m['downloadedBytes'] as int,
      totalBytes: m['totalBytes'] as int,
      tempPath: m['tempPath'] as String,
    );
  }

  final String url;
  final int downloadedBytes;
  final int totalBytes;
  final String tempPath;

  String toJson() => jsonEncode(<String, dynamic>{
        'url': url,
        'downloadedBytes': downloadedBytes,
        'totalBytes': totalBytes,
        'tempPath': tempPath,
      });
}

/// 下载客户端抽象（便于测试注入 Fake，避免直接耦合抽象类 [Dio]）。
///
/// 仅暴露 [ModelDownloadRepository] 需要的 `download` 能力。
abstract class ModelDownloadClient {
  /// 与 `dio.download` 同签名；[fileAccessMode]/[deleteOnError] 等透传。
  Future<Response> download(
    String urlPath,
    dynamic savePath, {
    ProgressCallback? onReceiveProgress,
    Map<String, dynamic>? queryParameters,
    CancelToken? cancelToken,
    bool deleteOnError,
    FileAccessMode fileAccessMode,
    String lengthHeader,
    Object? data,
    Options? options,
  });
}

/// 基于 [Dio] 的下载客户端实现。
class DioDownloadClient implements ModelDownloadClient {
  /// [dio] 默认 `Dio()`。
  DioDownloadClient([Dio? dio]) : _dio = dio ?? Dio();

  final Dio _dio;

  @override
  Future<Response> download(
    String urlPath,
    dynamic savePath, {
    ProgressCallback? onReceiveProgress,
    Map<String, dynamic>? queryParameters,
    CancelToken? cancelToken,
    bool deleteOnError = true,
    FileAccessMode fileAccessMode = FileAccessMode.write,
    String lengthHeader = Headers.contentLengthHeader,
    Object? data,
    Options? options,
  }) =>
      _dio.download(
        urlPath,
        savePath,
        onReceiveProgress: onReceiveProgress,
        queryParameters: queryParameters,
        cancelToken: cancelToken,
        deleteOnError: deleteOnError,
        fileAccessMode: fileAccessMode,
        lengthHeader: lengthHeader,
        data: data,
        options: options,
      );
}

/// 模型下载仓库。
///
/// 职责单一：基于 dio 的 HTTP Range 断点续传 + 指数退避重试 + 取消保留 `.part`
/// + 速度/ETA 计算 + 续传偏移持久化。磁盘空间预检由调用方
/// （[ModelDownloadNotifier]）负责，本仓库不接收 freeBytes、不做空间判断。
///
/// 下载完成后返回 `.part` 路径，交由 [ModelStorageRepository] 做 SHA256 校验
/// 与原子重命名（08-02）。
class ModelDownloadRepository {
  /// [client] 默认 [DioDownloadClient]；[prefs] 用于续传偏移持久化；[modelsDir] 可注入
  /// （测试用），缺省懒加载 `getApplicationSupportDirectory()/models`。
  ModelDownloadRepository(
    [ModelDownloadClient? client,
    this._prefs,
    this._modelsDir,
    this._sleep = _defaultSleep,
  ]) : _client = client ?? DioDownloadClient();

  final ModelDownloadClient _client;
  final SharedPreferences? _prefs;
  final Directory? _modelsDir;
  Directory? _resolvedModelsDir;

  /// 在途下载表（modelId → 控制器），用于去重，防止并发 start 对同一
  /// `.part` 重复以 append 写入导致字节错位、文件损坏。
  final Map<String, StreamController<DownloadProgress>> _active =
      <String, StreamController<DownloadProgress>>{};

  /// 重试退避的睡眠函数（可注入以加速测试）。
  final Future<void> Function(Duration) _sleep;

  static Future<void> _defaultSleep(Duration d) => Future.delayed(d);

  static const int _maxRetries = 3;
  static const List<int> _backoffSeconds = <int>[1, 2, 4];

  /// 速度平滑时间常数（秒）。
  ///
  /// 用于 EMA 低通滤波：值越大越平滑、对真实波动响应越慢。
  /// 此为业界下载器（aria2 等）通用的「指数滑动平均」去抖手段，
  /// 避免 dio 成簇、不规则回调带来的瞬时速度尖刺。
  static const double _speedSmoothingTau = 0.8;

  /// 速度/ETA 最小刷新间隔（毫秒）。
  ///
  /// 节流 UI 更新频率：两次回调之间若未超过该间隔，则沿用上一次
  /// 平滑后的速度/ETA，避免每个网络回调都刷新数字导致「疯狂抖动」。
  static const int _speedEmitIntervalMs = 500;

  /// 解析模型目录（懒加载）。调用方与存储层共用同一目录，保证 `.part` ↔ `.gguf` 路径一致。
  Future<Directory> _modelsDirectory() async {
    if (_modelsDir != null) return _modelsDir;
    if (_resolvedModelsDir != null) return _resolvedModelsDir!;
    final support = await getApplicationSupportDirectory();
    final dir = Directory('${support.path}/models');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
      _log.info('创建模型目录: ${dir.path}');
    }
    _resolvedModelsDir = dir;
    return dir;
  }

  /// 确保模型目录存在并返回其路径。
  ///
  /// 供下载前磁盘空间预检使用：先创建目录，再按其所在卷查询可用空间，
  /// 避免目录不存在时落到其他卷导致空间判断失真。内部复用 [_modelsDirectory] 缓存。
  Future<Directory> ensureModelsDirectory() async => _modelsDirectory();

  /// 临时下载文件路径（`{dir}/{id}.part`）。
  Future<String> partPathFor(ModelInfo model) async {
    final dir = await _modelsDirectory();
    return '${dir.path}/${model.id}.part';
  }

  /// 正式落盘路径（`{dir}/{id}.gguf`）。
  Future<String> finalPathFor(ModelInfo model) async {
    final dir = await _modelsDirectory();
    return '${dir.path}/${model.id}.gguf';
  }

  String _resumeKey(String id) => 'model_resume_$id';

  _ResumeInfo? _readResume(String id) {
    final prefs = _prefs;
    if (prefs == null) return null;
    final raw = prefs.getString(_resumeKey(id));
    if (raw == null) return null;
    try {
      return _ResumeInfo.fromJson(raw);
    } on Object {
      return null;
    }
  }

  Future<void> _persistResume(String id, _ResumeInfo info) async {
    final prefs = _prefs;
    if (prefs == null) return;
    await prefs.setString(_resumeKey(id), info.toJson());
  }

  Future<void> clearResume(String id) async {
    final prefs = _prefs;
    if (prefs == null) return;
    await prefs.remove(_resumeKey(id));
  }

  /// 开始下载（或断点续传），以 [DownloadProgress] 流暴露进度。
  ///
  /// [cancelToken] 用于取消；取消后保留 `.part` 并写入续传偏移，可再次 [start] 续传。
  Stream<DownloadProgress> start(
    ModelInfo model, {
    CancelToken? cancelToken,
  }) {
    // 在途去重：同一模型重复 start（并发/重建/重试竞态）复用既有流，
    // 避免两条 dio 流对同一个 .part 以 append 写入导致字节错位、文件损坏。
    final existing = _active[model.id];
    if (existing != null && !existing.isClosed) return existing.stream;

    final controller = StreamController<DownloadProgress>();
    _active[model.id] = controller;
    unawaited(
      _runDownload(model, cancelToken, controller)
          .whenComplete(() => _active.remove(model.id)),
    );
    return controller.stream;
  }

  Future<void> _runDownload(
    ModelInfo model,
    CancelToken? cancelToken,
    StreamController<DownloadProgress> controller,
  ) async {
    try {
      final dir = await _modelsDirectory();
      await dir.create(recursive: true);
      final tempPath = '${dir.path}/${model.id}.part';

      // 读续传偏移：resume 存在且 .part 文件在，则从 downloadedBytes 续传。
      final resume = _readResume(model.id);
      int start = 0;
      if (resume != null && File(resume.tempPath).existsSync()) {
        start = resume.downloadedBytes;
      }

      final totalBytes = model.sizeBytes;
      int received = start;

      // 速度/ETA 贯穿整段下载（含重试）不重置，避免续传/重试后首帧速度归零。
      double curSpeed = 0;
      int curEta = 0;
      DateTime? lastCbTime; // 上一帧回调时间，用于求相邻帧增量速度
      int lastCbReceived = start;
      var lastSpeedEmit = DateTime.now(); // 上次刷新速度/ETA 的时刻

      for (int attempt = 0; attempt <= _maxRetries; attempt++) {
        // 全新下载（start==0）清除可能存在的脏 .part，避免 append 叠加导致损坏。
        if (start == 0) {
          final stale = File(tempPath);
          if (await stale.exists()) await stale.delete();
        }

        // 重试间隔含退避 sleep，会把「相差数秒、字节几乎未变」算进 dt 得到虚低速度；
        // 重置帧时间戳，让重试后首帧重新播种，但保留 curSpeed（EMA）避免显示归零。
        lastCbTime = null;

        try {
          await _client.download(
            model.url,
            tempPath,
            options: Options(headers: <String, dynamic>{'Range': 'bytes=$start-'}),
            fileAccessMode: FileAccessMode.append,
            deleteOnError: false,
            cancelToken: cancelToken,
            onReceiveProgress: (int count, int total) {
              received = start + count;
              final now = DateTime.now();

              // 1) 用相邻两帧的增量求「瞬时速度」，再用带时间常数的 EMA
              //    低通滤波平滑（业界下载器通用做法）。dio 的回调成簇、不规则，
              //    原始窗口均值会随 dt/db 剧烈波动；EMA 自适应系数
              //    alpha = 1 - e^(-dt/tau) 让平滑量随帧间隔自动调节，既不丢真
              //    也不会被单帧尖刺带飞。
              if (lastCbTime != null) {
                final dtCb = now.difference(lastCbTime!).inMicroseconds / 1e6;
                final dbCb = received - lastCbReceived;
                if (dtCb > 0 && dbCb > 0) {
                  final instant = dbCb / dtCb;
                  final alpha = 1 - exp(-dtCb / _speedSmoothingTau);
                  curSpeed = curSpeed == 0
                      ? instant
                      : curSpeed + alpha * (instant - curSpeed);
                }
              }
              lastCbTime = now;
              lastCbReceived = received;

              // 2) 速度/ETA 节流：仅每隔 _speedEmitIntervalMs 才用平滑后的速度
              //    重算 ETA；其余回调沿用上次数值，避免数字逐帧跳动造成「疯狂抖动」。
              //    进度百分比仍每帧更新，进度条保持顺滑，二者解耦。
              final speedStale = now.difference(lastSpeedEmit).inMilliseconds >=
                  _speedEmitIntervalMs;
              if (speedStale) {
                lastSpeedEmit = now;
                final remaining = totalBytes - received;
                curEta = curSpeed > 0 ? (remaining / curSpeed).ceil() : 0;
              }

              final percent = totalBytes > 0 ? received / totalBytes : 0.0;
              if (!controller.isClosed) {
                controller.add(Downloading(
                  percent: percent,
                  receivedBytes: received,
                  totalBytes: totalBytes,
                  speedBps: curSpeed,
                  etaSec: curEta,
                ));
              }
            },
          );

          // 成功：清除续传偏移，发出完成进度并关闭。
          await clearResume(model.id);
          if (!controller.isClosed) {
            controller.add(Downloading(
              percent: 1.0,
              receivedBytes: totalBytes,
              totalBytes: totalBytes,
              speedBps: 0,
              etaSec: 0,
            ));
          }
          await controller.close();
          return;
        } on DioException catch (e) {
          if (e.type == DioExceptionType.cancel) {
            // 取消：保留 .part，持久化当前已收偏移，发出 Canceled。
            await _persistResume(model.id, _ResumeInfo(
              url: model.url,
              downloadedBytes: received,
              totalBytes: totalBytes,
              tempPath: tempPath,
            ));
            if (!controller.isClosed) controller.add(const Canceled());
            await controller.close();
            return;
          }
          if (attempt < _maxRetries) {
            _log.warning('下载失败，第 $attempt 次重试: ${e.message}');
            await _sleep(Duration(seconds: _backoffSeconds[attempt]));
            continue;
          }
          if (!controller.isClosed) {
            controller.add(DownloadError(e.message ?? '下载失败'));
          }
          await controller.close();
          return;
        }
      }
    } on Object catch (e, stack) {
      _log.error('下载异常', error: e, stackTrace: stack);
      if (!controller.isClosed) {
        controller.add(DownloadError(e.toString()));
      }
      await controller.close();
    }
  }

  /// 暂停当前下载：取消 token 并触发续传偏移持久化（见 [_runDownload] 取消分支）。
  void pause(CancelToken token) => token.cancel();

  /// 恢复下载：复用续传偏移重新 [start]。
  Stream<DownloadProgress> resume(
    ModelInfo model, {
    CancelToken? cancelToken,
  }) =>
      start(model, cancelToken: cancelToken);
}
