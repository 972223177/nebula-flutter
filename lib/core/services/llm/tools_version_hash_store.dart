/// 外部服务工具清单版本哈希（tools_version_hash）存储。
///
/// 服务端在登录/注册响应中下发工具清单版本哈希（SHA-256），客户端据此判断
/// 本地缓存的工具列表是否仍与当前服务端装配一致：
/// - 登录/注册（含 token 重连）成功后，把下发 hash 写入本 store；
/// - [NebulaServiceRegistry] 消费本 store 的 hash：hash 匹配则直接用缓存、
///   推理前不再调用 `external/tools/list`；hash 变化（服务端发版后重登）则
///   主动刷新一次缓存。
///
/// 工具为服务端静态装配，仅在服务端发版时变化，因此**会话内 hash 不变**，
/// 无需每次推理拉取工具列表（AC「外部服务工具列表缓存改造」）。
///
/// 纯 Dart（core），不依赖 feature 层，符合 core 单向依赖铁律。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nebula_flutter/core/utils/providers.dart' show sharedPreferencesProvider;

/// tools_version_hash 持久化 key（SharedPreferences）。
const String kToolsVersionHashKey = 'tools_version_hash';

/// 外部服务工具清单版本哈希 Notifier（全局 SSOT）。
///
/// state 即当前会话已记录的 hash（String?）。null 表示「尚未从登录响应记录」。
class ToolsVersionHashStore extends Notifier<String?> {
  @override
  String? build() {
    final prefs = ref.read(sharedPreferencesProvider);
    final raw = prefs.getString(kToolsVersionHashKey);
    return (raw == null || raw.isEmpty) ? null : raw;
  }

  /// 更新工具清单版本哈希（登录/注册/token 重连成功后调用）。
  ///
  /// 为空串/null 视为清除（不持久化空值，落盘用删除）。更新后同步持久化。
  void update(String? hash) {
    final normalized = (hash == null || hash.isEmpty) ? null : hash;
    if (state == normalized) return;
    state = normalized;
    _persist(normalized);
  }

  /// 清空 hash（登出时调用，避免下次登录误判 hash 未变）。
  void clear() => update(null);

  /// 持久化；null 时删除 key（不残留空串）。
  void _persist(String? hash) {
    final prefs = ref.read(sharedPreferencesProvider);
    try {
      if (hash == null) {
        prefs.remove(kToolsVersionHashKey);
      } else {
        prefs.setString(kToolsVersionHashKey, hash);
      }
    } catch (e) {
      // 存储失败仅记录，不阻断登录流程（hash 仅影响工具缓存刷新时机）。
      // ignore: avoid_print
      print('[ToolsVersionHashStore] 持久化失败: $e');
    }
  }
}

/// tools_version_hash Store Provider（全局共享，keepAlive）。
///
/// [AuthRepository] 登录/注册成功后写入；[NebulaServiceRegistry] 消费以驱动
/// 工具列表缓存刷新。
final toolsVersionHashStoreProvider =
    NotifierProvider<ToolsVersionHashStore, String?>(ToolsVersionHashStore.new);
