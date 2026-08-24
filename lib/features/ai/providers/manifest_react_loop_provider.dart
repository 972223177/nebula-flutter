import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/services/llm/manifest/manifest_react_loop_port.dart';

/// ReAct 循环端口 Provider（reactLoop mode 注入源）。
///
/// **M4 预留**：reactLoop mode 委托现有 [AssistantService.processMessageStream]，
/// 属 AI 助手专属，本阶段尚未装配（返回 null，ManifestSkill 遇 reactLoop 返回
/// SkillFailure「未装配」）。M4 落地时在此注入 feature 实现包装 AssistantService
/// 并移除文档 §6.3 的「保留代码不重写」标记。
final manifestReactLoopPortProvider = Provider<ManifestReactLoopPort?>(
  (ref) => null,
);
