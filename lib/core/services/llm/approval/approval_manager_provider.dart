import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/services/llm/approval/approval_manager.dart';
import 'package:nebula_flutter/core/services/llm/approval/approval_preferences.dart';
import 'package:nebula_flutter/core/services/llm/approval/approval_preferences_notifier.dart';

/// 审批管理器 Provider（Phase 1b D，Phase 4 接 Ref 读/写偏好）。
///
/// 2026-08-15 从 `features/ai/providers/smart_reply_service_provider.dart`
/// 拆出下沉至 core：被 core 工具执行编排（function_calling_providers）与 feature
/// Notifier 跨层复用，依赖全为 core。管理器本身无 Flutter 依赖；UI 桥接
/// （[ApprovalDialog]）由 Notifier 在 build 阶段经 `globalNavigatorKeyProvider`
/// 注入 [ApprovalManager.dialogHandler]。keepAlive 单例。[ref] 注入使 Layer2
/// per-skill 信任与「永久信任」回写 [approvalPreferencesProvider] 生效。
///
/// [WR-01]：全局「信任全部」模式由 [approvalPreferencesProvider] 持久化，此处经
/// `ref.watch` 读取 globalMode 并传入 [ApprovalManager.trustAll]，使设置页开关真正
/// 生效（切换 globalMode 会重建 Manager、清空内存缓存，符合预期）。
final approvalManagerProvider = Provider<ApprovalManager>((ref) {
  final prefs = ref.watch(approvalPreferencesProvider);
  return ApprovalManager(
    ref: ref,
    trustAll: prefs.globalMode == ApprovalGlobalMode.trustAll,
  );
});
