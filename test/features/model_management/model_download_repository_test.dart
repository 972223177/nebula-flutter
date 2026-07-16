import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:nebula_flutter/features/model_management/data/models/model_info.dart';
import 'package:nebula_flutter/features/model_management/data/repositories/model_download_repository.dart';

/// 测试用模型：小体积，避免真实写入 688MB。
const ModelInfo _testModel = ModelInfo(
  id: 'test',
  name: 'Test',
  sizeBytes: 1024,
  quant: 'Q4_K_M',
  url: 'https://example.com/test.gguf',
);

/// 记录 FakeDio.download 一次调用的关键参数。
class _FakeDownloadCall {
  const _FakeDownloadCall({
    required this.url,
    required this.savePath,
    required this.rangeHeader,
    required this.fileAccessMode,
    required this.start,
  });

  final String url;
  final String savePath;
  final String? rangeHeader;
  final FileAccessMode fileAccessMode;
  final int start;
}

/// 手写 FakeClient（不依赖 mockito）：内存中模拟分块写入、Range 续传、取消与失败注入。
class _FakeClient implements ModelDownloadClient {
  /// 每次 download 调用的参数记录。
  final List<_FakeDownloadCall> calls = <_FakeDownloadCall>[];

  /// 模拟下载总字节数。
  int totalBytes = 1024;

  /// 剩余连续失败次数（每次 download 消耗一次，抛连接错误）。
  int failRemaining = 0;

  /// 首块写完后是否立即取消（用于续传/取消场景）。
  bool cancelAfterFirstChunk = false;

  /// 每块写入后的延迟（模拟真实网络的时间间隔，用于速度/ETA 平滑测试）。
  /// 为 null 时不延迟（保持其余用例快速执行）。
  Duration? chunkDelay;

  @override
  Future<Response> download(
    String urlPath,
    dynamic savePath, {
    ProgressCallback? onReceiveProgress,
    Map<String, dynamic>? queryParameters,
    ReadOnlyCancelToken? cancelToken,
    bool deleteOnError = true,
    FileAccessMode fileAccessMode = FileAccessMode.write,
    String lengthHeader = Headers.contentLengthHeader,
    Object? data,
    Options? options,
  }) async {
    final headers = options?.headers ?? <String, dynamic>{};
    final rangeHeader = headers['Range'] as String?;
    var start = 0;
    if (rangeHeader != null && rangeHeader.startsWith('bytes=')) {
      final v = rangeHeader.substring('bytes='.length);
      if (v.endsWith('-')) start = int.tryParse(v.substring(0, v.length - 1)) ?? 0;
    }
    calls.add(_FakeDownloadCall(
      url: urlPath,
      savePath: savePath,
      rangeHeader: rangeHeader,
      fileAccessMode: fileAccessMode,
      start: start,
    ));

    if (failRemaining > 0) {
      failRemaining--;
      throw DioException(
        requestOptions: RequestOptions(path: urlPath),
        type: DioExceptionType.connectionError,
        message: 'injected connection error',
      );
    }

    final file = File(savePath);
    final mode =
        fileAccessMode == FileAccessMode.append ? FileMode.append : FileMode.write;
    final sink = file.openWrite(mode: mode);
    final remaining = totalBytes - start;
    const chunk = 256;
    var written = 0;
    while (written < remaining) {
      if (cancelToken != null && cancelToken.isCancelled) {
        await sink.flush();
        await sink.close();
        throw DioException(
          requestOptions: RequestOptions(path: urlPath),
          type: DioExceptionType.cancel,
          message: 'canceled',
        );
      }
      final n = (remaining - written) < chunk ? (remaining - written) : chunk;
      sink.add(List.filled(n, 0));
      written += n;
      onReceiveProgress?.call(start + written, totalBytes);
      if (chunkDelay != null) await Future.delayed(chunkDelay!);
      if (cancelAfterFirstChunk && written >= chunk) {
        cancelToken?.cancel();
        await sink.flush();
        await sink.close();
        throw DioException(
          requestOptions: RequestOptions(path: urlPath),
          type: DioExceptionType.cancel,
          message: 'canceled mid-stream',
        );
      }
    }
    await sink.flush();
    await sink.close();
    return Response(requestOptions: RequestOptions(path: urlPath), statusCode: 200);
  }
}

void main() {
  group('ModelDownloadRepository', () {
    test('start 首次下载 应 发出 downloading 并以完整字节结束', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final dir = await Directory.systemTemp.createTemp('dl1_');
      final fake = _FakeClient()..totalBytes = 1024;
      final repo = ModelDownloadRepository(fake, prefs, dir);

      final progress = await repo.start(_testModel).toList();

      expect(progress, isNotEmpty);
      final last = progress.last;
      expect(last, isA<Downloading>());
      final done = last as Downloading;
      expect(done.receivedBytes, 1024);
      expect(done.percent, closeTo(1.0, 1e-6));
      // 成功后清除续传偏移。
      expect(prefs.getString('model_resume_test'), isNull);
      // .part 文件保留且长度完整。
      final part = File('${dir.path}/test.part');
      expect(part.existsSync(), isTrue);
      expect(part.lengthSync(), 1024);
    });

    test('start 第二次带 Range 头与 append 应 从偏移续传', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final dir = await Directory.systemTemp.createTemp('dl2_');
      final fake = _FakeClient()
        ..totalBytes = 1024
        ..cancelAfterFirstChunk = true;
      final repo = ModelDownloadRepository(fake, prefs, dir);

      // 第一次：首块后取消。
      final token = CancelToken();
      await repo.start(_testModel, cancelToken: token).last;
      // 第二次：续传。
      await repo.start(_testModel).toList();

      expect(fake.calls.length, 2);
      final second = fake.calls[1];
      expect(second.fileAccessMode, FileAccessMode.append);
      expect(second.rangeHeader, 'bytes=256-');
    });

    test('start 连续失败 3 次 应 指数退避 1s 2s 4s 后 emit error', () async {
      final dir = await Directory.systemTemp.createTemp('dl3_');
      final fake = _FakeClient()
        ..totalBytes = 1024
        ..failRemaining = 99;
      // 捕获退避时长，立即返回（不真实等待）。
      final backoff = <Duration>[];
      // _prefs 传 null：错误路径不触碰持久化。
      final repo = ModelDownloadRepository(
        fake,
        null,
        dir,
        (d) {
          backoff.add(d);
          return Future<void>.value();
        },
      );

      final progress = await repo.start(_testModel).toList();

      // 4 次尝试（首次 + 3 重试），全部失败。
      expect(fake.calls.length, 4);
      // 指数退避序列 [1s, 2s, 4s]。
      expect(
        backoff,
        <Duration>[
          const Duration(seconds: 1),
          const Duration(seconds: 2),
          const Duration(seconds: 4),
        ],
      );
      expect(progress.last, isA<DownloadError>());
    });

    test('start 被取消 应 保留 part 文件并写入 resume 键', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final dir = await Directory.systemTemp.createTemp('dl4_');
      final fake = _FakeClient()
        ..totalBytes = 1024
        ..cancelAfterFirstChunk = true;
      final repo = ModelDownloadRepository(fake, prefs, dir);

      final token = CancelToken();
      await repo.start(_testModel, cancelToken: token).last;

      final part = File('${dir.path}/test.part');
      expect(part.existsSync(), isTrue);
      expect(part.lengthSync(), 256);
      final raw = prefs.getString('model_resume_test');
      expect(raw, isNotNull);
      final m = jsonDecode(raw!) as Map<String, dynamic>;
      expect(m['downloadedBytes'], 256);
      expect(m['tempPath'], '${dir.path}/test.part');
    });

    test('start 给定预置 resume 偏移 应 从偏移续传', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final dir = await Directory.systemTemp.createTemp('dl5_');
      // 预置 .part（256 字节）+ resume JSON。
      final part = File('${dir.path}/test.part');
      part.writeAsBytesSync(List.filled(256, 0));
      await prefs.setString('model_resume_test', jsonEncode(<String, dynamic>{
        'url': _testModel.url,
        'downloadedBytes': 256,
        'totalBytes': 1024,
        'tempPath': part.path,
      }));

      final fake = _FakeClient()..totalBytes = 1024;
      final repo = ModelDownloadRepository(fake, prefs, dir);

      await repo.start(_testModel).toList();

      expect(fake.calls.length, 1);
      expect(fake.calls[0].rangeHeader, 'bytes=256-');
      expect(fake.calls[0].fileAccessMode, FileAccessMode.append);
    });

    test('start 并发重复调用 应 复用既有流 仅发起一次下载', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final dir = await Directory.systemTemp.createTemp('dl6_');
      final fake = _FakeClient()..totalBytes = 1024;
      final repo = ModelDownloadRepository(fake, prefs, dir);

      // 两次 start 并发（不 await 完成）：第二次应命中在途去重守卫。
      final s1 = repo.start(_testModel);
      repo.start(_testModel); // 并发重复调用，应复用既有流、不新发起下载

      // 守护命中时底层仅发起一次 download（单控制器）。
      await s1.toList();
      expect(fake.calls.length, 1);
    });

    test('start 恒定速率下载 速度应平滑且下载中不为零', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final dir = await Directory.systemTemp.createTemp('dl7_');
      // 每块 256B、间隔 300ms → 恒定速率；首个回调在延迟前触发（~0ms），
      // 在途事件落在 0/300/600ms，末次跨越 500ms 节流窗口可观察到 ETA。
      final fake = _FakeClient()
        ..totalBytes = 1024
        ..chunkDelay = const Duration(milliseconds: 300);
      final repo = ModelDownloadRepository(fake, prefs, dir);

      final progress = await repo.start(_testModel).toList();
      final inProgress = progress
          .whereType<Downloading>()
          .where((e) => e.percent < 1.0)
          .toList();
      expect(inProgress, isNotEmpty);

      // 首帧无上一帧时间戳、速度暂为 0；其后帧 EMA 已播种，应 > 0。
      final stable = inProgress.skip(1);
      expect(stable, isNotEmpty);
      for (final e in stable) {
        expect(e.speedBps, greaterThan(0),
            reason: '下载中速度不应归零（防抖动回归）');
      }
      // 末帧（完成前最后一次）应已越过节流窗口，ETA 被计算且 > 0。
      expect(inProgress.last.etaSec, greaterThan(0));

      // 恒定速率下，EMA 平滑后速度应稳定：最大不超过最小 2 倍
      //（逐帧原始速度若直接展示会随网络回调剧烈跳动）。
      final speeds = stable.map((e) => e.speedBps).toList();
      final minS = speeds.reduce(min);
      final maxS = speeds.reduce(max);
      expect(maxS, lessThanOrEqualTo(minS * 2.0),
          reason: 'EMA 平滑后速度应保持稳定，不得出现数量级抖动');
    });
  });
}
