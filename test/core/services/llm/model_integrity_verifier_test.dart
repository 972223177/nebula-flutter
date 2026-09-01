/// ModelIntegrityVerifier（模型完整性校验器，v14）单元测试。
///
/// 行为契约：
/// - 无基线首验 → TOFU 锚定（`firstUse`）；seed digest 与实得一致 → `download`；
/// - size+mtime 命中缓存 → 零哈希开销秒回（verifiedAt 不刷新）；
/// - stat 变化但内容一致（重算 == 基线）→ refreshStat 更新 size/mtime，基线不动；
/// - 内容被篡改（重算 != 基线）→ 抛 ModelLoadException(integrityFailure: true)，
///   且基线 sha256 保持原值（永不被重算结果覆盖）；
/// - 文件不存在 → 抛 integrityFailure 且基线一并删除。
library;

import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/llm/model_integrity_verifier.dart';
import 'package:nebula_flutter/core/services/llm/model_storage_repository.dart'
    show ModelLoadException;
import 'package:nebula_flutter/core/services/local/database.dart';

void main() {
  late AppDatabase db;
  late Directory temp;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    temp = await Directory.systemTemp.createTemp('integrity_test');
  });
  tearDown(() async {
    await db.close();
    await temp.delete(recursive: true);
  });

  ModelIntegrityVerifier verifier({
    Future<String?> Function(String id)? persistedShaLookup,
  }) =>
      ModelIntegrityVerifier(
        dao: db.modelIntegrityBaselinesDao,
        persistedShaLookup: persistedShaLookup,
      );

  Future<File> writeModel(String name, List<int> bytes) async {
    final f = File('${temp.path}/$name');
    await f.writeAsBytes(bytes);
    return f;
  }

  /// 独立计算文件 SHA256（期望值与实现同依赖、不同代码路径）。
  Future<String> hashOf(File f) async =>
      crypto.sha256.convert(await f.readAsBytes()).toString();

  test('无基线首验应 按 firstUse 锚定（TOFU）', () async {
    final f = await writeModel('a.gguf', List.generate(1024, (i) => i % 256));
    await verifier().verify(id: 'a', file: f);

    final r = await db.modelIntegrityBaselinesDao.baselineFor('a');
    expect(r, isNotNull);
    expect(r!.source, 'firstUse');
    expect(r.sha256, hasLength(64));
    expect(r.sizeBytes, 1024);
  });

  test('seed digest 与实得一致应 按 download 锚定（迁移 seed）', () async {
    final f = await writeModel('a.gguf', List.generate(1024, (i) => i % 256));
    final digest = await hashOf(f);
    await verifier(
      persistedShaLookup: (id) async => id == 'a' ? digest : null,
    ).verify(id: 'a', file: f);

    final r = await db.modelIntegrityBaselinesDao.baselineFor('a');
    expect(r!.source, 'download');
    expect(r.sha256, digest);
  });

  test('size+mtime 命中缓存应 秒回且不刷新 verifiedAt', () async {
    final f = await writeModel('a.gguf', List.generate(1024, (i) => i % 256));
    final v = verifier();
    await v.verify(id: 'a', file: f);
    final first = await db.modelIntegrityBaselinesDao.baselineFor('a');

    await v.verify(id: 'a', file: f);
    final second = await db.modelIntegrityBaselinesDao.baselineFor('a');

    expect(second!.verifiedAt, first!.verifiedAt,
        reason: '缓存命中不写库，verifiedAt 不变');
    expect(second.sizeBytes, first.sizeBytes);
  });

  test('stat 变化但内容一致应 refreshStat 更新 size/mtime 且基线不动', () async {
    final f = await writeModel('a.gguf', List.generate(1024, (i) => i % 256));
    final digest = await hashOf(f);
    final dao = db.modelIntegrityBaselinesDao;
    // 手动锚定一个「过期 stat」（真实文件内容一致但 size/mtime 记录不同）。
    await dao.anchorBaseline(
      id: 'a',
      sha256: digest,
      sizeBytes: 1,
      mtimeMs: 1,
      source: 'download',
    );

    await verifier().verify(id: 'a', file: f);

    final r = await dao.baselineFor('a');
    expect(r!.sha256, digest, reason: '基线不动');
    expect(r.sizeBytes, 1024, reason: 'refreshStat 更新为真实 size');
    expect(r.mtimeMs, greaterThan(1));
  });

  test('内容被篡改（同 size 不同内容）应 抛 integrityFailure 且基线不动', () async {
    final f = await writeModel('a.gguf', List.generate(1024, (i) => i % 256));
    await verifier().verify(id: 'a', file: f);
    final anchored = await db.modelIntegrityBaselinesDao.baselineFor('a');

    // 篡改：同体积替换内容（size/mtime 随之变化 → 触发重算比对）。
    await f.writeAsBytes(List.generate(1024, (i) => (i * 7 + 3) % 256));

    ModelLoadException? caught;
    try {
      await verifier().verify(id: 'a', file: f);
    } on ModelLoadException catch (e) {
      caught = e;
    }
    expect(caught, isNotNull, reason: '篡改必须拒载');
    expect(caught!.integrityFailure, isTrue);

    final after = await db.modelIntegrityBaselinesDao.baselineFor('a');
    expect(after!.sha256, anchored!.sha256, reason: '基线 sha256 保持原值');
  });

  test('文件不存在应 抛 integrityFailure 且删除基线', () async {
    final f = await writeModel('a.gguf', List.generate(64, (i) => i));
    await verifier().verify(id: 'a', file: f);
    await f.delete();

    ModelLoadException? caught;
    try {
      await verifier().verify(id: 'a', file: f);
    } on ModelLoadException catch (e) {
      caught = e;
    }
    expect(caught!.integrityFailure, isTrue);
    expect(await db.modelIntegrityBaselinesDao.baselineFor('a'), isNull,
        reason: '懒清理：文件删除后基线一并清理');
  });
}
