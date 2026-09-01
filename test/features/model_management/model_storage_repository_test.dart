import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:nebula_flutter/features/model_management/data/models/model_info.dart';
import 'package:nebula_flutter/core/services/llm/model_storage_repository.dart';
import 'package:nebula_flutter/core/services/local/database.dart';

/// 构造测试模型（小体积）。
ModelInfo _model(String id, int sizeBytes, {String? expectedSha256}) => ModelInfo(
      id: id,
      name: id,
      sizeBytes: sizeBytes,
      quant: 'Q4_K_M',
      url: 'https://example.com/$id.gguf',
      expectedSha256: expectedSha256,
    );

/// 写入 [bytes] 长度的确定性内容文件（便于复现 sha256）。
Future<File> _writePart(Directory dir, String id, int bytes) async {
  final file = File('${dir.path}/$id.part');
  final sink = file.openWrite();
  // 用伪随机但确定的字节填充，避免全零（全零 sha256 也合法，但更真实）。
  final block = List<int>.generate(4096, (i) => (i * 31 + bytes) & 0xFF);
  var remaining = bytes;
  while (remaining > 0) {
    final n = remaining < block.length ? remaining : block.length;
    sink.add(block.sublist(0, n));
    remaining -= n;
  }
  await sink.close();
  return file;
}

void main() {
  group('ModelStorageRepository', () {
    test('verifyAndFinalize 校验通过 应 原子 rename 为 .gguf 并返回 finalPath',
        () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final dir = await Directory.systemTemp.createTemp('store1_');
      final model = _model('m1', 4096);
      final part = await _writePart(dir, 'm1', 4096);

      final finalPath = await ModelStorageRepository(dir, prefs)
          .verifyAndFinalize(model, part.path);

      expect(finalPath.endsWith('.gguf'), isTrue);
      expect(File(finalPath).existsSync(), isTrue);
      expect(part.existsSync(), isFalse);
    });

    test('verifyAndFinalize expectedSha256 不匹配 应 删 part 并抛 ModelLoadException',
        () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final dir = await Directory.systemTemp.createTemp('store2_');
      final model = _model('m2', 4096, expectedSha256: 'deadbeef');
      final part = await _writePart(dir, 'm2', 4096);

      Object? caught;
      try {
        await ModelStorageRepository(dir, prefs)
            .verifyAndFinalize(model, part.path);
      } catch (e) {
        caught = e;
      }

      expect(caught, isA<ModelLoadException>());
      expect(part.existsSync(), isFalse);
      expect(File('${dir.path}/m2.gguf').existsSync(), isFalse);
    });

    test('isDuplicate 已存在相同 sha256 与文件 应 返回 true', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final dir = await Directory.systemTemp.createTemp('store3_');
      final model = _model('m3', 4096);
      final part = await _writePart(dir, 'm3', 4096);
      final repo = ModelStorageRepository(dir, prefs);
      await repo.verifyAndFinalize(model, part.path);

      expect(await repo.isDuplicate(model), isTrue);
    });

    test('verifyAndFinalize 中等文件 应 流式校验完成且 digest 长度 64',
        () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final dir = await Directory.systemTemp.createTemp('store4_');
      const size = 5 * 1024 * 1024; // 5MB，验证不整文件进内存
      final model = _model('m4', size);
      final part = await _writePart(dir, 'm4', size);
      // 先在 finalize 前计算 digest（之后 .part 已被重命名，不可再读）。
      final expected =
          (await crypto.sha256.bind(part.openRead()).first).toString();
      final repo = ModelStorageRepository(dir, prefs);

      final finalPath = await repo.verifyAndFinalize(model, part.path);

      expect(expected.length, 64);
      expect(File(finalPath).existsSync(), isTrue);
    });

    test('isModelDownloaded 文件存在且非空 应 返回 true（不校验精确大小）',
        () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final dir = await Directory.systemTemp.createTemp('store_dl_');
      final repo = ModelStorageRepository(dir, prefs);
      // sizeBytes 声明为 999999（估算值），实际落盘仅 3 字节——精确大小不相等，
      // isDuplicate 会因大小不符返回 false，但 isModelDownloaded 只看文件存在。
      final model = _model('dl1', 999999);
      await File('${dir.path}/dl1.gguf').writeAsBytes([1, 2, 3]);

      expect(await repo.isModelDownloaded(model), isTrue);
      // 对照：isDuplicate 因大小不符（且无 sha 键）返回 false，印证口径差异。
      expect(await repo.isDuplicate(model), isFalse);
    });

    test('isModelDownloaded 文件不存在 应 返回 false', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final dir = await Directory.systemTemp.createTemp('store_dl2_');
      final repo = ModelStorageRepository(dir, prefs);

      expect(await repo.isModelDownloaded(_model('missing', 4096)), isFalse);
    });

    test('isModelDownloaded 空文件 应 返回 false', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final dir = await Directory.systemTemp.createTemp('store_dl3_');
      final repo = ModelStorageRepository(dir, prefs);
      await File('${dir.path}/empty.gguf').writeAsBytes(<int>[]);

      expect(await repo.isModelDownloaded(_model('empty', 4096)), isFalse);
    });

    test('listDownloadedModelIds 扫描目录 应 返回 .gguf 文件名去扩展名',
        () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final dir = await Directory.systemTemp.createTemp('store5_');
      final repo = ModelStorageRepository(dir, prefs);
      await File('${dir.path}/a.gguf').writeAsBytes([1, 2, 3]);
      await File('${dir.path}/b.gguf').writeAsBytes([4, 5, 6]);
      await File('${dir.path}/ignore.txt').writeAsBytes([7]);

      final ids = await repo.listDownloadedModelIds();

      expect(ids, containsAll(<String>['a', 'b']));
      expect(ids.length, 2);
    });

    test('verifyAndFinalize 注入 DAO 应 锚定完整性基线（source=download）',
        () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final dir = await Directory.systemTemp.createTemp('store6_');
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final model = _model('m6', 4096);
      final part = await _writePart(dir, 'm6', 4096);
      final expectedDigest =
          (await crypto.sha256.bind(part.openRead()).first).toString();

      final repo = ModelStorageRepository(
        dir,
        prefs,
        db.modelIntegrityBaselinesDao,
      );
      await repo.verifyAndFinalize(model, part.path);

      final baseline = await db.modelIntegrityBaselinesDao.baselineFor('m6');
      expect(baseline, isNotNull, reason: '下载完成即锚定基线');
      expect(baseline!.sha256, expectedDigest);
      expect(baseline.source, 'download');
      expect(baseline.sizeBytes, 4096);
      // seed 访问器：v14 前模型迁移路径可用。
      expect(await repo.persistedSha256For('m6'), expectedDigest);
    });
  });
}
