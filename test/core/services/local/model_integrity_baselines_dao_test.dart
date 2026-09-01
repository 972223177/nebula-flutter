/// ModelIntegrityBaselinesDao（模型完整性基线 DAO，v14）单元测试。
///
/// 行为契约：
/// - anchorBaseline 写完整行（含基线 sha256），重复锚定按 PK 覆盖（重新下载语义）；
/// - refreshStat 仅更新 size/mtime/verifiedAt，**基线 sha256 不动**（篡改防护根本）；
/// - deleteBaseline 按模型 id 删除。
library;

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nebula_flutter/core/services/local/database.dart';

void main() {
  late AppDatabase db;

  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() async => db.close());

  test('anchorBaseline 应 写入完整基线行', () async {
    final dao = db.modelIntegrityBaselinesDao;
    await dao.anchorBaseline(
      id: 'qwen3',
      sha256: 'a' * 64,
      sizeBytes: 1024,
      mtimeMs: 1000,
      source: 'download',
    );

    final r = await dao.baselineFor('qwen3');
    expect(r, isNotNull);
    expect(r!.sha256, 'a' * 64);
    expect(r.sizeBytes, 1024);
    expect(r.mtimeMs, 1000);
    expect(r.source, 'download');
  });

  test('anchorBaseline 重复锚定应 覆盖（重新下载语义）', () async {
    final dao = db.modelIntegrityBaselinesDao;
    await dao.anchorBaseline(
      id: 'qwen3',
      sha256: 'a' * 64,
      sizeBytes: 1024,
      mtimeMs: 1000,
      source: 'firstUse',
    );
    await dao.anchorBaseline(
      id: 'qwen3',
      sha256: 'b' * 64,
      sizeBytes: 2048,
      mtimeMs: 2000,
      source: 'download',
    );

    final r = await dao.baselineFor('qwen3');
    expect(r!.sha256, 'b' * 64);
    expect(r.sizeBytes, 2048);
    expect(r.source, 'download');
  });

  test('refreshStat 应 只更新 size/mtime/verifiedAt，基线 sha256 不动', () async {
    final dao = db.modelIntegrityBaselinesDao;
    await dao.anchorBaseline(
      id: 'qwen3',
      sha256: 'a' * 64,
      sizeBytes: 1024,
      mtimeMs: 1000,
      source: 'download',
    );
    final before = await dao.baselineFor('qwen3');

    await dao.refreshStat(id: 'qwen3', sizeBytes: 4096, mtimeMs: 9000);

    final after = await dao.baselineFor('qwen3');
    expect(after!.sha256, 'a' * 64, reason: '基线 sha256 永不被重算结果覆盖');
    expect(after.source, 'download');
    expect(after.sizeBytes, 4096);
    expect(after.mtimeMs, 9000);
    expect(after.verifiedAt, greaterThanOrEqualTo(before!.verifiedAt));
  });

  test('deleteBaseline 应 按模型 id 删除且不影响其他行', () async {
    final dao = db.modelIntegrityBaselinesDao;
    await dao.anchorBaseline(
      id: 'qwen3',
      sha256: 'a' * 64,
      sizeBytes: 1024,
      mtimeMs: 1000,
      source: 'download',
    );
    await dao.anchorBaseline(
      id: 'minicpm5',
      sha256: 'b' * 64,
      sizeBytes: 2048,
      mtimeMs: 2000,
      source: 'firstUse',
    );

    await dao.deleteBaseline('qwen3');

    expect(await dao.baselineFor('qwen3'), isNull);
    expect(await dao.baselineFor('minicpm5'), isNotNull);
  });

  test('baselineFor 不存在的 id 应 返回 null', () async {
    expect(await db.modelIntegrityBaselinesDao.baselineFor('nope'), isNull);
  });
}
