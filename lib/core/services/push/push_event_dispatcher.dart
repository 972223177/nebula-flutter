import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/generated/nebula/conversation/conversation.pb.dart';
import 'package:nebula_flutter/generated/nebula/friend/friend.pb.dart';
import 'package:nebula_flutter/generated/nebula/message/message.pb.dart';
import 'package:nebula_flutter/generated/nebula/message_type.pbenum.dart';
import 'package:nebula_flutter/generated/nebula/sensitiveword/sensitive_word.pb.dart';
import 'package:nebula_flutter/core/utils/nebula_logger.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec_provider.dart';

/// 推送事件统一分发入口。
///
/// 封装 [GrpcCodec] 的 15 个 `subscribe<T>()` 调用为强类型 Stream getter，
/// 供 [PushEventRouter] 启动时注册系统级路由，业务 Feature 也可按需消费。
///
/// ## 错误处理策略
/// - payload 为空或反序列化失败时仅打 warning 日志，**跳过该事件不抛**，
///   避免一个坏事件阻塞整条 Stream。
/// - LOGOUT / DISCONNECT 事件本身无 payload，但仍正常触发空事件流。
///
/// ## 性能
/// 每个 Stream getter 内部使用 lazy 缓存（首次访问时订阅一次并缓存 Stream 引用），
/// 多次调用同类型 getter 返回相同 Stream 实例。
class PushEventDispatcher {
  static final _log = const NebulaLogger('PushEventDispatcher');

  final GrpcCodec _codec;

  /// 缓存各事件类型的反序列化 Stream，避免重复 subscribe 重复解码。
  final Map<int, Stream<dynamic>> _streamCache = {};

  PushEventDispatcher(this._codec);

  /// 通用订阅入口：首次调用时订阅并缓存，后续调用返回缓存的 Stream。
  ///
  /// [fromBuffer] 将 payload bytes 转换为强类型对象 T。
  /// 反序列化失败时仅打 warning 日志，**不抛**——避免一个坏事件阻塞整条流。
  Stream<T> _subscribe<T>(int eventType, T Function(List<int>) fromBuffer) {
    final cached = _streamCache[eventType];
    if (cached != null) {
      // 首次缓存时已按 T 强类型化，直接返回即可。
      return cached as Stream<T>;
    }
    final raw = _codec.subscribe(eventType: eventType, fromBuffer: fromBuffer);
    final wrapped = raw.handleError(
      (Object e, StackTrace st) {
        _log.warning('推送事件反序列化失败 eventType=$eventType: $e');
        // 堆栈由 error 级别日志补打，便于排查而不污染业务日志级别。
        _log.error('推送事件反序列化堆栈', error: e, stackTrace: st);
      },
      test: (e) => true,
    );
    // 同一 eventType 第一次进入时 T 已确定；后续 cast 安全。
    _streamCache[eventType] = wrapped as Stream<dynamic>;
    return wrapped;
  }

  // ─────────────────────────────────────────
  // 消息相关
  // ─────────────────────────────────────────

  /// 新聊天消息（CHAT_MESSAGE = 1）。
  Stream<ChatMessage> get onChatMessage => _subscribe(
        PushEventType.CHAT_MESSAGE.value,
        ChatMessage.fromBuffer,
      );

  /// 已读回执（READ_RECEIPT = 12）。
  Stream<ReadReceiptPayload> get onReadReceipt => _subscribe(
        PushEventType.READ_RECEIPT.value,
        ReadReceiptPayload.fromBuffer,
      );

  /// 送达确认（DELIVERY_ACK = 13）。
  Stream<DeliveryAckPayload> get onDeliveryAck => _subscribe(
        PushEventType.DELIVERY_ACK.value,
        DeliveryAckPayload.fromBuffer,
      );

  // ─────────────────────────────────────────
  // 好友相关
  // ─────────────────────────────────────────

  /// 好友请求（FRIEND_REQUEST = 2）。
  Stream<FriendRequestPayload> get onFriendRequest => _subscribe(
        PushEventType.FRIEND_REQUEST.value,
        FriendRequestPayload.fromBuffer,
      );

  /// 好友请求被通过（FRIEND_ACCEPTED = 3）。
  Stream<FriendAcceptedPayload> get onFriendAccepted => _subscribe(
        PushEventType.FRIEND_ACCEPTED.value,
        FriendAcceptedPayload.fromBuffer,
      );

  /// 用户在线状态变更（STATUS_CHANGED = 14）。
  Stream<StatusChangedPayload> get onStatusChanged => _subscribe(
        PushEventType.STATUS_CHANGED.value,
        StatusChangedPayload.fromBuffer,
      );

  // ─────────────────────────────────────────
  // 群聊相关
  // ─────────────────────────────────────────

  /// 群创建（GROUP_CREATED = 5）。
  Stream<GroupCreatedPayload> get onGroupCreated => _subscribe(
        PushEventType.GROUP_CREATED.value,
        GroupCreatedPayload.fromBuffer,
      );

  /// 群邀请（GROUP_INVITED = 6）。
  Stream<GroupInvitedPayload> get onGroupInvited => _subscribe(
        PushEventType.GROUP_INVITED.value,
        GroupInvitedPayload.fromBuffer,
      );

  /// 群解散（GROUP_DISSOLVED = 7）。
  Stream<GroupDissolvedPayload> get onGroupDissolved => _subscribe(
        PushEventType.GROUP_DISSOLVED.value,
        GroupDissolvedPayload.fromBuffer,
      );

  /// 群信息更新（GROUP_UPDATED = 8）。
  Stream<GroupUpdatedPayload> get onGroupUpdated => _subscribe(
        PushEventType.GROUP_UPDATED.value,
        GroupUpdatedPayload.fromBuffer,
      );

  /// 成员加入（MEMBER_JOINED = 9）。
  Stream<MemberJoinedPayload> get onMemberJoined => _subscribe(
        PushEventType.MEMBER_JOINED.value,
        MemberJoinedPayload.fromBuffer,
      );

  /// 成员退出（MEMBER_LEFT = 10）。
  Stream<MemberLeftPayload> get onMemberLeft => _subscribe(
        PushEventType.MEMBER_LEFT.value,
        MemberLeftPayload.fromBuffer,
      );

  /// 成员被踢（MEMBER_KICKED = 11）。
  Stream<MemberKickedPayload> get onMemberKicked => _subscribe(
        PushEventType.MEMBER_KICKED.value,
        MemberKickedPayload.fromBuffer,
      );

  // ─────────────────────────────────────────
  // 系统级（无 payload）
  // ─────────────────────────────────────────

  /// 服务端强制登出（LOGOUT = 4，payload 为空，仅触发）。
  ///
  /// 返回 [Stream] 而不是 [Stream<void>]，避免在 `_subscribe<void>` 路径下
  /// 出现 `null` 写入 `void` 返回值的 lint 告警。订阅方应忽略具体值，仅
  /// 关心事件发生本身。
  Stream<Object?> get onLogout => _subscribe<Object?>(
        PushEventType.LOGOUT.value,
        (_) => null,
      );

  /// 服务端通知断连（DISCONNECT = 15，payload 为空，仅触发）。
  Stream<Object?> get onDisconnect => _subscribe<Object?>(
        PushEventType.DISCONNECT.value,
        (_) => null,
      );

  // ─────────────────────────────────────────
  // 敏感词（业务级，由 SensitiveWordNotifier 内部 listen）
  // ─────────────────────────────────────────

  /// 敏感词词库更新（SENSITIVE_WORD_UPDATED = 16）。
  ///
  /// 服务端词库重载成功后推送；客户端收到后由 [SensitiveWordNotifier] 重新拉取全量词库。
  Stream<SensitiveWordUpdatedPayload> get onSensitiveWordUpdated => _subscribe(
        PushEventType.SENSITIVE_WORD_UPDATED.value,
        SensitiveWordUpdatedPayload.fromBuffer,
      );
}

/// Riverpod Provider：通过 [grpcCodecProvider] 注入 GrpcCodec。
final pushEventDispatcherProvider = Provider<PushEventDispatcher>((ref) {
  final codec = ref.watch(grpcCodecProvider);
  return PushEventDispatcher(codec);
});
