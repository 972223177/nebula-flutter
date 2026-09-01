import 'package:drift/drift.dart';

import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/core/services/local/tables/model_integrity_baselines_table.dart';

part 'model_integrity_baselines_dao.g.dart';

/// 模型完整性基线 DAO — SSOT 写库点
///
/// 供 [ModelIntegrityVerifier]（core/services/llm）读写基线：
/// - [baselineFor]：读单条基线（校验入口）；
/// - [anchorBaseline]：下载完成锚定 / 重新锚定（写完整行含基线 sha256）；
/// - [refreshStat]：校验通过后刷新 size/mtime（基线 sha256 **不动**）；
/// - [deleteBaseline]：文件删除后清理。
///
/// 基线 sha256 **只允许**在锚定时写入——重算结果永不上位为基线，
/// 否则「文件变了就重新信任」，篡改防护失效。
@DriftAccessor(tables: [ModelIntegrityBaselines])
class ModelIntegrityBaselinesDao extends DatabaseAccessor<AppDatabase>
    with _$ModelIntegrityBaselinesDaoMixin {
  ModelIntegrityBaselinesDao(super.db);

  /// 读取模型 id 对应的基线；无则 null。
  Future<ModelIntegrityBaselineRow?> baselineFor(String id) {
    return (select(modelIntegrityBaselines)..where((t) => t.id.equals(id)))
        .getSingleOrNull();
  }

  /// 锚定基线（首次/重新下载）：写完整行（含基线 sha256）。
  Future<void> anchorBaseline({
    required String id,
    required String sha256,
    required int sizeBytes,
    required int mtimeMs,
    required String source,
  }) {
    return into(modelIntegrityBaselines).insertOnConflictUpdate(
      ModelIntegrityBaselinesCompanion.insert(
        id: id,
        sha256: sha256,
        sizeBytes: sizeBytes,
        mtimeMs: mtimeMs,
        source: source,
        verifiedAt: DateTime.now().millisecondsSinceEpoch,
      ),
    );
  }

  /// 校验通过后刷新 size/mtime（基线 sha256 不动）。
  Future<void> refreshStat({
    required String id,
    required int sizeBytes,
    required int mtimeMs,
  }) {
    return (update(modelIntegrityBaselines)..where((t) => t.id.equals(id)))
        .write(ModelIntegrityBaselinesCompanion(
      sizeBytes: Value(sizeBytes),
      mtimeMs: Value(mtimeMs),
      verifiedAt: Value(DateTime.now().millisecondsSinceEpoch),
    ));
  }

  /// 删除模型 id 的基线（文件删除后清理）。
  Future<void> deleteBaseline(String id) {
    return (delete(modelIntegrityBaselines)..where((t) => t.id.equals(id)))
        .go();
  }
}
