import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/services/grpc/reconnect_compensation_service.dart';
import '../../../../core/utils/nebula_logger.dart';
import '../../../../generated/nebula/conversation/conversation.pb.dart';

/// 群聊状态占位（CONN-06 断连补偿阶段最小契约）。
///
/// 完整 Proto → Domain Model 转换、Hive 缓存写入与群成员 UI 渲染逻辑
/// 留待 Phase 3 群聊功能开发时实现。
class GroupState {
  const GroupState();
}

/// 群聊 Notifier（Riverpod 3.x）。
///
/// 当前阶段仅作为 [ReconnectCompensationService] 调用的目标：
/// - [onMembersUpdated] 接收群成员刷新结果
///
/// 内部状态更新、Proto → Domain Model 转换、Hive 写入留待 Phase 3。
class GroupNotifier extends Notifier<GroupState> {
  static final _log = NebulaLogger('GroupNotifier');

  @override
  GroupState build() => const GroupState();

  /// [ReconnectCompensationService] 调用：步骤 4 完成后写入内存 + Hive。
  void onMembersUpdated(String groupId, GroupMembersResp resp) {
    _log.debug(
      'onMembersUpdated groupId=$groupId, count=${resp.members.length}',
    );
  }
}

/// [GroupNotifier] 的 Provider 入口。
final groupNotifierProvider = NotifierProvider<GroupNotifier, GroupState>(
  GroupNotifier.new,
);
