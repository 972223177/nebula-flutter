import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/utils/providers.dart';

/// 「禁用聊天记录上下文」偏好（b1 / E4）。
///
/// - `true`：建议（上下文回复）tab 置灰、润色也不读取聊天记录（隐私/性能最稳）。
/// - `false`（默认）：启用上下文，建议 tab 可用性由「本会话是否有历史」决定。
///
/// 独立于 [ai_enabled_pref]：二者互不影响，关闭 AI 总开关不影响此偏好。
final aiContextPrefProvider =
    NotifierProvider<AiContextPrefNotifier, bool>(AiContextPrefNotifier.new);

class AiContextPrefNotifier extends Notifier<bool> {
  static const _key = 'ai_context_disabled_pref';

  @override
  bool build() =>
      ref.watch(sharedPreferencesProvider).getBool(_key) ?? false;

  /// 持久化并切换偏好（true=禁用上下文）。
  Future<void> setDisabled(bool v) async {
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.setBool(_key, v);
    state = v;
  }
}

/// 建议（上下文回复）是否可用（C2：模式可用性单一事实源）。
///
/// 仅当「未禁用聊天记录上下文」且「本会话有历史」时可用；后续新增
/// 翻译/摘要等模式时统一调用本函数，避免判断散落多处导致漏改。
bool canUseContextReply({
  required bool disableChatContext,
  required bool hasHistory,
}) =>
    !disableChatContext && hasHistory;
