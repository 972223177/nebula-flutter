import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart' as crypto;

import 'package:nebula_flutter/core/services/local/daos/model_integrity_baselines_dao.dart';
import 'package:nebula_flutter/core/utils/ai_smart_reply_log.dart';
import 'package:nebula_flutter/core/services/llm/model_storage_repository.dart'
    show ModelLoadException;

/// 模型完整性校验器（v14）。
///
/// **基线比对语义**（配合 `model_integrity_baselines` Drift 表）：
/// - `sizeBytes + mtimeMs` 与当前文件一致 → 缓存命中，**零哈希开销**秒回；
/// - 任一变化 → 重算 SHA256（Isolate，不阻塞 UI）→ **与基线比对**：
///   - 一致 → 文件内容未变（如 mtime 抖动），仅刷新行的 size/mtime；
///   - 不一致 → 抛 `ModelLoadException(integrityFailure: true)`，拒载，
///     UI 引导「删除后重新下载」；
/// - 无基线 → 首次锚定：下载链路已持久化的 digest（[persistedShaLookup]，
///   下载时已对服务端期望哈希校验过）与实得一致则 `source='download'`，
///   否则 `source='firstUse'`（TOFU：用户手动导入 / 内置模型首次装载）。
///
/// **基线 sha256 永不被重算结果覆盖**——这是篡改防护的根本；覆盖语义等于
/// 「变了就重新信任」，防护归零。
///
/// 调用时机：
/// 1. [ModelManager.load] 装载前（唯一装载收口点，四条链路全覆盖：
///    AIAssistant / SmartReply / Polish / RAG embedding），只验待加载文件；
/// 2. 模型设置页「设为默认」（UI 显式前置校验，阻塞式弹窗）。
class ModelIntegrityVerifier {
  static final _log = const AiSmartReplyLog('ModelIntegrityVerifier');

  /// 基线表 DAO（SSOT 写库点）。二选一：直接注入 [dao] 实例，或传
  /// [daoProvider] 惰性解析——**provider 构建不触库**（LLM 层不因接线而
  /// 初始化 Drift，否则无 Flutter binding 的纯 test() 环境构建
  /// modelManager 即崩）。
  final ModelIntegrityBaselinesDao? dao;
  final ModelIntegrityBaselinesDao Function()? daoProvider;

  /// 下载链路已持久化 digest 的查询（v14 前已下载模型的迁移 seed）。
  /// 传入 [ModelStorageRepository.persistedSha256For]；测试可注入 Fake。
  final Future<String?> Function(String id)? persistedShaLookup;

  ModelIntegrityVerifier({
    this.dao,
    this.daoProvider,
    this.persistedShaLookup,
  });

  ModelIntegrityBaselinesDao? _resolved;

  /// 首次使用才解析 DAO（缓存，避免重复解析）。
  ModelIntegrityBaselinesDao get _resolvedDao =>
      _resolved ??= dao ?? daoProvider!();

  /// 校验 [file]（模型 [id] 对应的 GGUF）。通过则正常返回；失败抛
  /// [ModelLoadException]（integrityFailure=true）。
  Future<void> verify({required String id, required File file}) async {
    final dao = _resolvedDao;
    if (!await file.exists()) {
      // 文件已删除：基线一并清理（懒清理，无需在删除入口逐一挂钩）。
      await dao.deleteBaseline(id);
      throw const ModelLoadException('模型文件不存在，无法校验',
          integrityFailure: true);
    }
    final stat = await file.stat();
    final size = stat.size;
    final mtime = stat.modified.millisecondsSinceEpoch;

    final baseline = await dao.baselineFor(id);
    if (baseline != null && baseline.sizeBytes == size && baseline.mtimeMs == mtime) {
      _log.debug('完整性校验命中缓存: $id (size+mtime 一致)');
      return;
    }

    final digest = await _hashFile(file);

    if (baseline == null) {
      // 首次锚定：优先对齐下载链路已校验的 digest（迁移 seed）。
      String source = 'firstUse';
      try {
        final seeded = await persistedShaLookup?.call(id);
        if (seeded == digest) source = 'download';
      } on Object catch (e) {
        _log.warning('seed 查询失败（按 firstUse 锚定）: $e');
      }
      await dao.anchorBaseline(
        id: id,
        sha256: digest,
        sizeBytes: size,
        mtimeMs: mtime,
        source: source,
      );
      _log.info('完整性基线首次锚定: $id (source=$source, ${formatBytes(size)})');
      return;
    }

    // 有基线但 size/mtime 变化 → 与基线比对（不是覆盖！见类注释）。
    if (digest == baseline.sha256) {
      await dao.refreshStat(id: id, sizeBytes: size, mtimeMs: mtime);
      _log.info('文件 stat 变化但内容一致（重算比对通过）: $id');
      return;
    }
    _log.warning(
      '完整性校验失败: $id 基线=${baseline.sha256} 实得=$digest '
      '(size $size / mtime $mtime)',
    );
    throw const ModelLoadException(
      '模型文件完整性校验失败（SHA256 与基线不一致，文件可能已被篡改），'
      '请到「设置 → 模型设置」删除后重新下载',
      integrityFailure: true,
    );
  }

  /// 全量流式 SHA256（独立 isolate，不阻塞 UI）。路径传入 isolate 内重建
  /// File（File 对象本身不可跨 isolate 发送，与旧扫描实现同模式）。
  Future<String> _hashFile(File file) {
    final path = file.path;
    return Isolate.run(() async {
      final f = File(path);
      final d = await crypto.sha256.bind(f.openRead()).first;
      return d.toString();
    });
  }

  /// 删除模型基线（模型被用户删除后的清理入口）。
  Future<void> clearBaseline(String id) => _resolvedDao.deleteBaseline(id);

  static String formatBytes(int bytes) {
    if (bytes >= 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)}GB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(0)}MB';
  }
}
