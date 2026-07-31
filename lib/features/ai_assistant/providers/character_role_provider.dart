import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/utils/providers.dart';
import 'package:nebula_flutter/features/ai_assistant/data/models/character_role.dart';
import 'package:nebula_flutter/features/ai_assistant/data/repositories/character_role_repo.dart';

/// 角色 Repo Provider（全局单例）。
final characterRoleRepoProvider = Provider<CharacterRoleRepo>((ref) {
  final repo = CharacterRoleRepo();
  final prefs = ref.watch(sharedPreferencesProvider);
  // 异步初始化，Provider 创建时同步返回 repo，init 在后台完成
  Future.microtask(() => repo.init(prefs));
  return repo;
});

/// 角色列表 Provider（所有角色）。
final characterListProvider = Provider<List<CharacterRole>>((ref) {
  return ref.watch(characterRoleRepoProvider).getAll();
});

/// 当前选中角色 Provider。
final currentCharacterProvider = Provider<CharacterRole>((ref) {
  return ref.watch(characterRoleRepoProvider).getCurrent();
});
