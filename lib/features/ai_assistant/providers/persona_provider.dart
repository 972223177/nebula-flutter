import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/services/local/database_provider.dart';
import 'package:nebula_flutter/core/utils/providers.dart'
    show sharedPreferencesProvider;
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart'
    show tokenManagerProvider;
import 'package:nebula_flutter/features/ai_assistant/data/models/assistant_session_model.dart';
import 'package:nebula_flutter/features/ai_assistant/data/repositories/assistant_session_repo.dart';

/// AI 助手会话 Repo Provider（T7 体系，基于 Drift，绑定当前用户）。
final assistantSessionRepoProvider = Provider<AssistantSessionRepo>((ref) {
  final db = ref.watch(appDatabaseProvider);
  final userId =
      ref.read(tokenManagerProvider).getCurrentUserId()?.toString() ?? '0';
  return AssistantSessionRepo(
    db.assistantSessionsDao,
    db.assistantPersonasDao,
    db.assistantSessionMessagesDao,
    userId,
  );
});

/// 人格列表 Provider（内置 + 用户自定义，按 sortOrder 排序）。
final personaListProvider = FutureProvider<List<AssistantPersona>>((ref) async {
  final repo = ref.watch(assistantSessionRepoProvider);
  await repo.seedBuiltinPersonas();
  return repo.loadPersonas();
});

/// 当前选中人格 Provider（SP 持久化当前 persona id）。
final currentPersonaProvider = FutureProvider<AssistantPersona>((ref) async {
  final repo = ref.watch(assistantSessionRepoProvider);
  final personas = await repo.loadPersonas();
  if (personas.isEmpty) {
    return const AssistantPersona(
      id: 'builtin_default',
      userId: '0',
      name: '小星',
      createdAt: 0,
    );
  }
  final prefs = ref.watch(sharedPreferencesProvider);
  final id = prefs.getString('ai_assistant_current_persona');
  return personas.firstWhere(
    (p) => p.id == id,
    orElse: () => personas.firstWhere(
      (p) => p.id == 'builtin_default',
      orElse: () => personas.first,
    ),
  );
});
