import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/llm/llm_providers.dart';
import 'package:nebula_flutter/features/model_management/data/models/model_info.dart';
import 'package:nebula_flutter/features/model_management/data/repositories/model_download_repository.dart';
import 'package:nebula_flutter/features/model_management/data/repositories/model_storage_repository.dart';
import 'package:nebula_flutter/features/model_management/providers/model_download_notifier.dart';
import 'package:nebula_flutter/core/services/platform_capability/platform_capability_detector.dart';

/// P0-4：下载前 RAM 预检集成测试。
///
/// 验证：内存不足时 [ModelDownloadNotifier.start] 提前转 [DownloadStatusError]
/// 且不触发实际下载（[ModelDownloadRepository.start] 未被调用）；内存充足时放行下载。
void main() {
  group('P0-4 RAM 预检', () {
    test('内存不足时拦截下载并转 DownloadStatusError，未触发 start', () async {
      final detector = _FakeDetector(
        availableMemoryBytes: 10 * 1024 * 1024, // 10MB，远小于所需
        freeDiskBytes: 100 * 1024 * 1024 * 1024,
      );
      final repo = _FakeRepo(Directory.systemTemp);
      final storage = _FakeStorage();

      final container = ProviderContainer(overrides: [
        platformCapabilityDetectorProvider.overrideWithValue(detector),
        modelDownloadRepositoryProvider.overrideWithValue(repo),
        modelStorageRepositoryProvider.overrideWithValue(storage),
      ]);

      final notifier =
          container.read(modelDownloadNotifierProvider('qwen3').notifier);
      await notifier.start();

      final state = container.read(modelDownloadNotifierProvider('qwen3'));
      expect(state, isA<DownloadStatusError>());
      expect(
        (state as DownloadStatusError).detail,
        contains('运行内存不足'),
      );
      // 关键：RAM 门控在 start() 之前拦截，仓库下载不应被调用。
      expect(repo.startInvoked, isFalse);
    });

    test('内存充足时放行，进入实际下载', () async {
      final detector = _FakeDetector(
        availableMemoryBytes: 2 * 1024 * 1024 * 1024, // 2GB，充足
        freeDiskBytes: 100 * 1024 * 1024 * 1024,
      );
      final repo = _FakeRepo(Directory.systemTemp);
      final storage = _FakeStorage();

      final container = ProviderContainer(overrides: [
        platformCapabilityDetectorProvider.overrideWithValue(detector),
        modelDownloadRepositoryProvider.overrideWithValue(repo),
        modelStorageRepositoryProvider.overrideWithValue(storage),
      ]);

      final notifier =
          container.read(modelDownloadNotifierProvider('qwen3').notifier);
      await notifier.start();

      final state = container.read(modelDownloadNotifierProvider('qwen3'));
      // Fake 仓库 start() 立即发 Canceled，notifier 据此转 Canceled 提前返回，
      // 证明 RAM 门控已放行并进入了实际下载分支。
      expect(state, isA<DownloadStatusCanceled>());
      expect(repo.startInvoked, isTrue);
    });
  });

  group('已落盘识别（与聊天页 listDownloadedModelIds 同口径）', () {
    test('文件已落盘时 卡片初始态 应 直接为 DownloadStatusDownloaded', () async {
      final detector = _FakeDetector();
      final repo = _FakeRepo(Directory.systemTemp);
      final storage = _FakeStorage()..downloaded = true;

      final container = ProviderContainer(overrides: [
        platformCapabilityDetectorProvider.overrideWithValue(detector),
        modelDownloadRepositoryProvider.overrideWithValue(repo),
        modelStorageRepositoryProvider.overrideWithValue(storage),
      ]);
      addTearDown(container.dispose);

      // 首次 read 触发 build → _checkAlreadyDownloaded（异步）。
      container.read(modelDownloadNotifierProvider('qwen3'));
      await Future<void>.delayed(const Duration(milliseconds: 10));

      final state = container.read(modelDownloadNotifierProvider('qwen3'));
      expect(state, isA<DownloadStatusDownloaded>());
    });

    test('文件已落盘时 start 应 短路为 DownloadStatusDownloaded 且不触发下载', () async {
      final detector = _FakeDetector();
      final repo = _FakeRepo(Directory.systemTemp);
      final storage = _FakeStorage()..downloaded = true;

      final container = ProviderContainer(overrides: [
        platformCapabilityDetectorProvider.overrideWithValue(detector),
        modelDownloadRepositoryProvider.overrideWithValue(repo),
        modelStorageRepositoryProvider.overrideWithValue(storage),
      ]);
      addTearDown(container.dispose);

      final notifier =
          container.read(modelDownloadNotifierProvider('qwen3').notifier);
      await notifier.start();

      final state = container.read(modelDownloadNotifierProvider('qwen3'));
      expect(state, isA<DownloadStatusDownloaded>());
      expect(repo.startInvoked, isFalse);
    });
  });
}

/// ── Fakes ────────────────────────────────────────────────────────────────

class _FakeDetector extends PlatformCapabilityDetector {
  _FakeDetector({this.availableMemoryBytes = 8 * 1024 * 1024 * 1024, this.freeDiskBytes = 100 * 1024 * 1024 * 1024});

  final int availableMemoryBytes;
  final int freeDiskBytes;

  @override
  Future<int> getAvailableMemoryBytes() async => availableMemoryBytes;

  @override
  Future<int> getFreeDiskBytes(String path) async => freeDiskBytes;
}

class _FakeStorage extends ModelStorageRepository {
  _FakeStorage() : super(Directory.systemTemp);

  bool duplicate = false;
  bool downloaded = false;

  @override
  Future<bool> isDuplicate(ModelInfo model) async => duplicate;

  @override
  Future<bool> isModelDownloaded(ModelInfo model) async => downloaded;
}

class _FakeRepo extends ModelDownloadRepository {
  _FakeRepo(Directory dir)
      : _dir = dir,
        super(null, null, dir);

  final Directory _dir;
  bool startInvoked = false;

  @override
  Future<Directory> ensureModelsDirectory() async => _dir;

  @override
  Stream<DownloadProgress> start(ModelInfo model, {ReadOnlyCancelToken? cancelToken}) {
    startInvoked = true;
    final controller = StreamController<DownloadProgress>();
    controller.add(const Canceled());
    controller.close();
    return controller.stream;
  }
}
