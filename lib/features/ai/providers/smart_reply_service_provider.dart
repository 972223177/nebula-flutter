import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/services/llm/llm_providers.dart';
import '../data/output_filter.dart';
import '../data/smart_reply_service.dart';
import 'output_filter_provider.dart';

/// 智能回复服务 Provider（09-06 SVC-02）。
///
/// keepAlive 单例；注入 [ModelManager]（chat 槽推理）+ [OutputFilter]（后处理）。
final smartReplyServiceProvider = Provider<SmartReplyService>((ref) {
  final svc = SmartReplyService(
    ref.watch(modelManagerProvider),
    ref.watch(outputFilterProvider),
  );
  ref.onDispose(() {});
  return svc;
});
