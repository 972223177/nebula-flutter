import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/features/ai/data/output_filter.dart';

/// 输出过滤器 Provider（09-02 SVC-03）。
///
/// keepAlive 单例；初始为空词库（退化为不过滤），词库由 [SensitiveWordNotifier]
/// 在登录后调用 `system/sensitive-word/download` 拉取、并经 [OutputFilter.setWords]
/// 注入重建 AC 自动机；收到 `SENSITIVE_WORD_UPDATED` 推送时热更新。本 Provider
/// 自身不发起任何网络请求。
final outputFilterProvider = Provider<OutputFilter>((ref) {
  final filter = OutputFilter();
  ref.onDispose(() {});
  return filter;
});
