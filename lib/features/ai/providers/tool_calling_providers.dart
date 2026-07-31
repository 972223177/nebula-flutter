import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/features/ai/data/tool_calling/tool_pipeline.dart';

/// 工具调用管道 Provider（09-03 SVC-06）。
///
/// keepAlive 单例；v1 无注册 handler，[ToolPipeline.dispatch] 必然返回 null。
final toolPipelineProvider = Provider<ToolPipeline>((ref) {
  final pipeline = ToolPipeline(const []);
  ref.onDispose(() {});
  return pipeline;
});
