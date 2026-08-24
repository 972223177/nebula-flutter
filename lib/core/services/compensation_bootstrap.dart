import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/features/chat/data/compensation/active_chat_message_step.dart';
import 'package:nebula_flutter/features/contact/data/compensation/friend_step.dart';
import 'package:nebula_flutter/features/conversation/data/compensation/compensation_complete_step.dart';
import 'package:nebula_flutter/features/conversation/data/compensation/conversation_list_step.dart';
import 'package:nebula_flutter/features/ai/providers/manifest_skills_refresh_step.dart'
    show ManifestSkillsRefreshStep;
import 'package:nebula_flutter/features/group/data/compensation/group_member_step.dart';
import 'package:nebula_flutter/core/services/grpc/compensation/compensation_step.dart';
import 'package:nebula_flutter/core/services/grpc/connection_provider.dart';
import 'package:nebula_flutter/core/services/grpc/reconnect_compensation_service.dart';
import 'package:nebula_flutter/core/services/llm/function_calling/external_tools_compensation_step.dart'
    show ExternalToolsRefreshStep;

/// 断连补偿装配层（app_init 组合根）。
///
/// P4：原注册表与装配 Provider 位于 `grpc/compensation/`、`grpc/reconnect_compensation_provider.dart`，
/// 导致 `core` 深层包直接 import `features/*` step class（core→features 反向依赖）。
/// 现把注册表 + 装配 Provider 上移到本文件（与 `app_init.dart` 同属组合根层），
/// `grpc/` 内部只定义 [CompensationStep] 接口与 [ReconnectCompensationService] 调度器，
/// 不再引用任何具体 step，分层回归单向（features → core，组合根 → 全部）。
///
/// 步骤间数据通过 [CompensationContext] 的 `get/set` 传递：
///
/// | 步骤 | 产出 | 消费 |
/// |------|------|------|
/// | 1 会话列表 | `ctx['convListResp']` | - |
/// | 2 活跃会话消息 | - | `ctx['convListResp']` |
/// | 3 好友 | - | - |
/// | 4 群成员 | - | `ctx['convListResp']` |
/// | 5 外部服务工具列表 | - | - |
/// | 6 Skill Manifest 清单 | - | - |
/// | 7 收尾通知 | - | `ctx.errors` + `ctx.startedAt` |
final compensationStepsProvider = Provider<List<CompensationStep>>((ref) {
  return const [
    ConversationListStep(),
    ActiveChatMessageStep(),
    FriendStep(),
    GroupMemberStep(),
    ExternalToolsRefreshStep(),
    ManifestSkillsRefreshStep(),
    CompensationCompleteStep(),
  ];
});

/// [ReconnectCompensationService] 单例 Provider。
///
/// 依赖 [grpcConnectionProvider] 的重连事件流 + [compensationStepsProvider]
/// 的步骤列表，Riverpod 在依赖变化或容器销毁时自动 dispose
/// -> 调用 [ReconnectCompensationService.dispose] 取消订阅。
final reconnectCompensationServiceProvider =
    Provider<ReconnectCompensationService>((ref) {
      final connection = ref.watch(grpcConnectionProvider);
      final steps = ref.watch(compensationStepsProvider);
      final service = ReconnectCompensationService(
        ref.container,
        connection.onReconnectSuccess,
        steps,
      );
      ref.onDispose(service.dispose);
      return service;
    });

/// 触发 [ReconnectCompensationService.start] 的副作用 Provider。
///
/// 用法（在 `app_init.dart` 中、gRPC 连接建立后）：
/// ```dart
/// ref.read(reconnectCompensationStartProvider);
/// ```
/// 多次调用 [ReconnectCompensationService.start] 安全的（内部判空），
/// 但 Provider 默认会被 cache，这里仅作为副作用入口，不应 `watch`。
final reconnectCompensationStartProvider = Provider<void>((ref) {
  ref.watch(reconnectCompensationServiceProvider).start();
});
