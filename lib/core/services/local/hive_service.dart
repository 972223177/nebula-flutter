import 'package:hive_ce_flutter/hive_ce_flutter.dart';
import 'package:path_provider/path_provider.dart';

import '../../utils/nebula_logger.dart';

/// Hive 本地存储服务。
/// 负责初始化 Hive、按 feature_entity 命名模式管理 Box。
class HiveService {
  static final _log = NebulaLogger('HiveService');
  static const int _currentSchemaVersion = 1;
  static const String _schemaVersionKey = 'schema_version';

  bool _initialized = false;
  final Map<String, Box> _boxes = {};

  /// 初始化 Hive，注册 schema 版本
  Future<void> init() async {
    if (_initialized) return;

    final dir = await getApplicationDocumentsDirectory();
    Hive.init(dir.path);
    _initialized = true;

    // 检查 schema 版本
    final metaBox = await Hive.openBox('_meta');
    final savedVersion = metaBox.get(_schemaVersionKey, defaultValue: 0);
    if (savedVersion != _currentSchemaVersion) {
      _log.warning(
        'Schema version mismatch: saved=$savedVersion, '
        'current=$_currentSchemaVersion',
      );
      await metaBox.put(_schemaVersionKey, _currentSchemaVersion);
    } else {
      _log.info('Schema version check passed: v$_currentSchemaVersion');
    }
    await metaBox.close();
  }

  /// 注册并打开指定名称的 Box
  Future<Box<T>> registerBox<T>(String name) async {
    if (_boxes.containsKey(name)) return _boxes[name] as Box<T>;
    final box = await Hive.openBox<T>(name);
    _boxes[name] = box;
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
