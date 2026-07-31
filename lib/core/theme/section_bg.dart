import 'package:flutter/material.dart';

import 'package:nebula_flutter/core/theme/app_opacity.dart';
import 'package:nebula_flutter/core/theme/aurora_colors.dart';

/// section 软分组底色（plan 极光主题 C）。
///
/// **暗色下**：用 [AuroraColors.onDeep] @ 6% 派生（与极光场 [seedDeep] 协调），
/// 取代 stock M3 中性灰 `surfaceContainerLow @ surfaceScrim`，避免灰化。
///
/// **light 下**：保持 `surfaceContainerLow @ surfaceScrim` 不变。
///
/// 6 处调用（conversation_tile / ai_assistant_entry_tile / friend_request_page /
/// add_friend_page / user_search_delegate / settings_page 三 section）已统一。
Color sectionBg(BuildContext context) {
  final theme = Theme.of(context);
  final scheme = theme.colorScheme;
  if (theme.brightness == Brightness.dark) {
    final auroraColors = theme.extension<AuroraColors>();
    if (auroraColors != null) {
      return auroraColors.onDeep.withValues(alpha: 0.06);
    }
  }
  return scheme.surfaceContainerLow.withValues(alpha: AppOpacity.surfaceScrim);
}
