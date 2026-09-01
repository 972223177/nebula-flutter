import 'package:drift/drift.dart';

/// 模型完整性基线表 — Drift 表定义
///
/// 存储每个已落盘 GGUF 的 **SHA256 基线**，供装载前完整性校验
/// （ModelIntegrityVerifier → ModelManager.load）比对：
/// - 基线锚定来源：下载完成时对（可能为空的）服务端期望哈希校验后写入
///   （`source='download'`）；用户手动导入的模型在首次设置页校验时锚定
///   （`source='firstUse'`，TOFU）。内置模型（bundled）随包分发不可变，
///   首次装载校验时锚定。
/// - 失效判定：`sizeBytes` + `mtimeMs` 与当前文件一致 → 命中缓存秒回；
///   任一变化 → 重算并与**基线 sha256 比对**（匹配才更新行，基线永不被
///   重算结果覆盖——否则篡改防护失效）。
///
/// 注：移动端文件系统 mtime 为秒级精度，「同秒内篡改且 size 不变」为可
/// 接受的极端残余风险。
@DataClassName('ModelIntegrityBaselineRow')
class ModelIntegrityBaselines extends Table {
  @override
  String get tableName => 'model_integrity_baselines';

  @override
  Set<Column> get primaryKey => {id};

  /// 模型 id（即 `{modelsDir}/{id}.gguf` 的文件名去扩展名，路径由 id 派生，
  /// 无需单独存路径列）。
  TextColumn get id => text().withLength(min: 1, max: 128)();
  TextColumn get sha256 => text().withLength(min: 64, max: 64)();
  IntColumn get sizeBytes => integer()();
  IntColumn get mtimeMs => integer()();
  /// 基线锚定来源：`download`（下载时校验）/ `firstUse`（首次装载 TOFU）。
  TextColumn get source => text().withLength(min: 1, max: 16)();
  IntColumn get verifiedAt => integer()();
}
