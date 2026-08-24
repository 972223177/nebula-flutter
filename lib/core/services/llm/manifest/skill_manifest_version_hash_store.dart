/// Skill Manifest 版本哈希存储（镜像 `tools_version_hash`，Skill 动态化 §三）。
///
/// 服务端在登录/注册响应中下发 `skills_version_hash`（SHA-256），客户端据此判断
/// 本地缓存 manifest 清单是否仍与服务端一致：
/// - 登录/注册（含 token 重连）成功后，把下发 hash 写入本 store；
/// - [ManifestSkillRegistry] 消费本 store 的 hash：hash 匹配则直接用缓存、
///   **不再调 external/skills/list**；hash 变化（后端发版后重登）则主动刷新；
/// - 清单本身也持久化（[saveManifests] / [restoreManifests]），使 app 重启后无需
///   重新拉取——「首次拉取」仅在首次安装 / 清缓存时发生。
///
/// 纯 Dart（core），不依赖 feature 层，符合 core 单向依赖铁律。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nebula_flutter/core/utils/providers.dart' show sharedPreferencesProvider;
import 'package:nebula_flutter/generated/nebula/external/skill_manifest.pb.dart'
    show ListSkillManifestsResult;

/// skills_version_hash 持久化 key（SharedPreferences）。
const String kSkillsVersionHashKey = 'skills_version_hash';

/// Skill Manifest 清单持久化 key（SharedPreferences）。
const String kSkillsListResultKey = 'skills_list_result';

/// Skill Manifest 版本哈希存储 Notifier（全局 SSOT）。
///
/// state 即当前会话已记录的 hash（String?）。null 表示「尚未从登录响应记录」。
class SkillManifestVersionHashStore extends Notifier<String?> {
  @override
  String? build() {
    final prefs = ref.read(sharedPreferencesProvider);
    final raw = prefs.getString(kSkillsVersionHashKey);
    return (raw == null || raw.isEmpty) ? null : raw;
  }

  /// 更新版本哈希（登录/注册/token 重连成功后调用）。
  ///
  /// 为空串/null 视为清除（不持久化空值，落盘用删除）。更新后同步持久化。
  void update(String? hash) {
    final normalized = (hash == null || hash.isEmpty) ? null : hash;
    if (state == normalized) return;
    state = normalized;
    _persist(normalized);
  }

  /// 持久化清单（[ManifestSkillRegistry] 刷新成功后写入）。
  ///
  /// 存 [ListSkillManifestsResult] 的 protobuf JSON，重启后经 [restoreManifests]
  /// 恢复，使「首次拉取」仅在首次安装 / 清缓存时发生。
  void saveManifests(ListSkillManifestsResult result) {
    final prefs = ref.read(sharedPreferencesProvider);
    try {
      prefs.setString(kSkillsListResultKey, result.writeToJson());
    } catch (e) {
      // ignore: avoid_print
      print('[SkillManifestVersionHashStore] 清单持久化失败: $e');
    }
  }

  /// 恢复持久化的清单；无缓存 / 解析失败返回 null。
  ListSkillManifestsResult? restoreManifests() {
    final prefs = ref.read(sharedPreferencesProvider);
    final raw = prefs.getString(kSkillsListResultKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      return ListSkillManifestsResult.fromJson(raw);
    } catch (e) {
      // ignore: avoid_print
      print('[SkillManifestVersionHashStore] 清单反序列化失败（忽略并重拉）: $e');
      return null;
    }
  }

  /// 清空 hash（登出时调用，避免下次登录误判 hash 未变）。
  void clear() {
    update(null);
    _clearManifests();
  }

  /// 清空持久化的清单。
  void _clearManifests() {
    final prefs = ref.read(sharedPreferencesProvider);
    try {
      prefs.remove(kSkillsListResultKey);
    } catch (e) {
      // ignore: avoid_print
      print('[SkillManifestVersionHashStore] 清空清单失败: $e');
    }
  }

  /// 持久化 hash；null 时删除 key（不残留空串）。
  void _persist(String? hash) {
    final prefs = ref.read(sharedPreferencesProvider);
    try {
      if (hash == null) {
        prefs.remove(kSkillsVersionHashKey);
      } else {
        prefs.setString(kSkillsVersionHashKey, hash);
      }
    } catch (e) {
      // ignore: avoid_print
      print('[SkillManifestVersionHashStore] 持久化失败: $e');
    }
  }
}

/// skills_version_hash Store Provider（全局共享，keepAlive）。
final skillManifestVersionHashStoreProvider =
    NotifierProvider<SkillManifestVersionHashStore, String?>(
  SkillManifestVersionHashStore.new,
);
