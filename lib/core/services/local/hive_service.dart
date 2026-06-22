import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_ce_flutter/hive_ce_flutter.dart';
import 'package:path_provider/path_provider.dart';

import '../../utils/nebula_logger.dart';

/// Hive 本地存储服务。
///
/// 负责初始化 Hive、按 feature_entity 命名模式管理 Box、以及 schema 版本
/// 变更时的缓存清理。
///
/// ## Schema 版本策略
///
/// Hive 用于缓存服务端数据（消息、会话等），是可重拉的非权威数据源。
/// 因此 schema 升级不执行逐字段迁移，而是**清空所有数据 Box**：
///
/// 1. 版本号递增 → 关闭所有数据 Box → 删除 Box 文件 → 下次访问自动重建
/// 2. 仅 `_meta` Box 保留（它只存 schema_version 一个键）
///
/// 需要版本递增的场景：
/// - Hive TypeAdapter 升级导致旧序列化格式不兼容
/// - Box 命名约定整体变更
/// - Proto 定义发生不兼容变更（极少，Protobuf 天然向后兼容）
///
/// 注：仅增删 Proto 字段不需要递增版本号（Protobuf 向后兼容）。
class HiveService {
  static final _log = NebulaLogger('HiveService');
  // v2: 切换 hive → hive_ce,Box 文件格式不兼容,需要清空旧数据
  static const int _currentSchemaVersion = 2;
  static const String _schemaVersionKey = 'schema_version';
  static const String _metaBoxName = '_meta';
  static const String _boxRegistryKey = '_box_registry';

  bool _initialized = false;
  final Map<String, Box> _boxes = {};

  /// 初始化 Hive，检测并处理 schema 版本变更。
  Future<void> init() async {
    if (_initialized) return;

    final dir = await getApplicationDocumentsDirectory();
    Hive.init(dir.path);
    _initialized = true;

    // ── Schema 版本检查 ──
    final metaBox = await Hive.openBox(_metaBoxName);
    final savedVersion = metaBox.get(_schemaVersionKey, defaultValue: 0) as int;
    if (savedVersion != _currentSchemaVersion) {
      _log.warning(
        'Schema 版本变更: v$savedVersion → v$_currentSchemaVersion，将清空所有数据 Box',
      );
      await metaBox.put(_schemaVersionKey, _currentSchemaVersion);
      await _migrateDataBoxes(metaBox);
    } else {
      _log.info('Schema 版本检查通过: v$_currentSchemaVersion');
    }
    await metaBox.close();
  }

  /// 清空所有数据 Box。
  ///
  /// 策略：
  /// 1. 从 `_meta` Box 的 [_boxRegistryKey] 读取所有数据 Box 名称
  /// 2. 逐个关闭 → 删除 Hive 文件
  /// 3. 兜底：扫描 Hive 存储目录,删除所有非 `_meta` 的 `.hive*` 文件
  ///    (处理老版本无注册表,或 hive → hive_ce 跨大版本时残留的 Box 文件)
  Future<void> _migrateDataBoxes(Box metaBox) async {
    final registry = List<String>.from(
      metaBox.get(_boxRegistryKey, defaultValue: <String>[]) as List,
    );
    // 合并注册表 + Hive 已知的所有 box
    final allNames = <String>{
      ...registry,
    };
    // 先按注册表 + 已知 box 逐个清理
    var cleared = 0;
    for (final boxName in allNames) {
      cleared += await _deleteOneBox(boxName);
    }
    // 兜底：扫盘,处理无注册表记录或 hive → hive_ce 跨版本残留
    cleared += await _purgeOrphanBoxFiles();
    // 清空注册表（旧版本数据全部删除）
    await metaBox.put(_boxRegistryKey, <String>[]);
    if (cleared > 0) {
      _log.info('Schema 迁移完成：已清理 $cleared 个旧版本数据 Box');
    }
  }

  /// 关闭并删除单个 Box 文件
  Future<int> _deleteOneBox(String boxName) async {
    if (_boxes.containsKey(boxName)) {
      try {
        await _boxes[boxName]!.close();
      } catch (_) {}
      _boxes.remove(boxName);
    }
    if (Hive.isBoxOpen(boxName)) {
      try {
        await Hive.box(boxName).close();
      } catch (_) {}
    }
    try {
      await Hive.deleteBoxFromDisk(boxName);
      return 1;
    } catch (e) {
      _log.warning('删除 Box "$boxName" 失败: $e');
      return 0;
    }
  }

  /// 兜底：删除 Hive 存储目录下所有非 `_meta` 的残留 box 文件。
  ///
  /// 解决两个场景:
  /// 1. 老版本无注册表:迁移前根本没机会写 `_box_registry`,所以注册表为空
  /// 2. hive → hive_ce 跨大版本:Box 文件格式不兼容,但 box 文件仍散落在磁盘
  Future<int> _purgeOrphanBoxFiles() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      var deleted = 0;
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        final name = entity.uri.pathSegments.last;
        // 匹配 .hive / .hivec / .lock
        const suffixes = ['.hive', '.hivec', '.lock'];
        final isHiveFile =
            suffixes.any((s) => name.endsWith(s)) && !name.startsWith('$_metaBoxName.');
        if (!isHiveFile) continue;
        try {
          await entity.delete();
          deleted++;
        } catch (e) {
          _log.warning('删除残留文件 "$name" 失败: $e');
        }
      }
      return deleted;
    } catch (e) {
      _log.warning('扫描 Hive 目录失败: $e');
      return 0;
    }
  }

  /// 注册并打开指定名称的 Box。
  ///
  /// 首次注册时会将 box 名写入 `_meta` 的注册表，供 schema 迁移时批量清理。
  /// 若类型不匹配（如之前无类型打开过），删除旧 Box 并重新创建。
  Future<Box<T>> registerBox<T>(String name) async {
    if (_boxes.containsKey(name)) return _boxes[name] as Box<T>;
    Box<T> box;
    try {
      box = await Hive.openBox<T>(name);
    } catch (e) {
      // 类型不兼容或文件损坏时删除重建
      _log.warning('打开 Box "$name" 失败，删除重建: $e');
      try {
        await Hive.deleteBoxFromDisk(name);
      } catch (_) {}
      box = await Hive.openBox<T>(name);
    }
    _boxes[name] = box;

    // 记录到 _meta 注册表（迁移时需要知道有哪些 Box 存在）
    final metaBox = await Hive.openBox(_metaBoxName);
    final registry = List<String>.from(
      metaBox.get(_boxRegistryKey, defaultValue: <String>[]) as List,
    );
    if (!registry.contains(name)) {
      registry.add(name);
      await metaBox.put(_boxRegistryKey, registry);
    }
    await metaBox.close();
    return box;
  }

  /// 向指定 Box 写入值
  Future<void> put(String boxName, String key, dynamic value) async {
    final box = await _getOrRegisterBox(boxName);
    await box.put(key, value);
  }

  /// 从指定 Box 读取值
  T? get<T>(String boxName, String key) {
    final box = _boxes[boxName];
    if (box == null) return null;
    return box.get(key) as T?;
  }

  /// 从指定 Box 删除键
  Future<void> delete(String boxName, String key) async {
    final box = await _getOrRegisterBox(boxName);
    await box.delete(key);
  }

  /// 清空指定 Box
  Future<void> clear(String boxName) async {
    final box = await _getOrRegisterBox(boxName);
    await box.clear();
  }

  Future<Box> _getOrRegisterBox(String name) async {
    if (_boxes.containsKey(name)) return _boxes[name]!;
    return registerBox(name);
  }

  /// 释放所有资源
  Future<void> dispose() async {
    for (final box in _boxes.values) {
      await box.close();
    }
    _boxes.clear();
  }
}

/// [HiveService] 的 Riverpod Provider。
final hiveServiceProvider = Provider<HiveService>((ref) => HiveService());
