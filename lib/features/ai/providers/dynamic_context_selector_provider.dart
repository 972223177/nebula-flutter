import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/services/llm/llm_providers.dart';
import 'package:nebula_flutter/core/services/local/database_provider.dart';
import 'package:nebula_flutter/features/ai/data/content_extractor.dart';
import 'package:nebula_flutter/features/ai/data/dynamic_context_selector.dart';

/// 动态上下文选择器 Provider（09-05 SVC-01）。
///
/// keepAlive 单例；注入 [ModelManager] + [MessagesDao] + [TextOnlyContentExtractor]。
final dynamicContextSelectorProvider =
    Provider<DynamicContextSelector>((ref) {
  final selector = DynamicContextSelector(
    ref.watch(modelManagerProvider),
    ref.watch(messagesDaoProvider),
    TextOnlyContentExtractor(),
  );
  ref.onDispose(() {});
  return selector;
});
