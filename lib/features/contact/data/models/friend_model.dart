import 'package:drift/drift.dart' show Value;
import 'package:nebula_flutter/core/services/local/database.dart';
import 'package:nebula_flutter/core/services/server_clock.dart';
import 'package:nebula_flutter/generated/nebula/friend/friend.pbenum.dart';

/// 好友 Domain Model。
///
/// 字段对齐 Drift 表 `friends`（lib/core/services/local/tables/friends_table.dart）。
/// 复合主键 (userId, uid) — 写入时需 userId 参数。
class FriendModel {
  final int uid;
  final String? username;
  final String? displayName;
  final String? avatarUrl;
  final String? remark;
  final String status; // 好友状态
  final int? createdAt;
  /// 拼音首字母（A-Z 或 '#'），由 DAO 在写入时算好并持久化（性能项 B2）。
  /// 分组时复用，避免运行时逐条查表；null 表示历史脏数据，分组回退计算。
  final String? pinyin;

  const FriendModel({
    required this.uid,
    this.username,
    this.displayName,
    this.avatarUrl,
    this.remark,
    this.status = 'active',
    this.createdAt,
    this.pinyin,
  });

  /// 显示名：displayName > username > 'Unknown'。
  String get display => displayName ?? username ?? 'Unknown';

  // ── Drift ↔ Domain ──

  /// Domain → Drift Companion
  ///
  /// 复合主键 (userId, uid) 都要填,userId 由调用方传入(Notifier 持有 userId 上下文)。
  FriendsCompanion toCompanion({required String userId}) {
    return FriendsCompanion(
      userId: Value(userId),
      uid: Value(uid),
      username: Value(username),
      displayName: Value(displayName),
      avatarUrl: Value(avatarUrl),
      remark: Value(remark),
      status: Value(status),
      createdAt: Value(createdAt),
      pinyin: Value(pinyin),
    );
  }

  /// Drift Row → Domain
  factory FriendModel.fromDrift(Friend data) {
    return FriendModel(
      uid: data.uid,
      username: data.username,
      displayName: data.displayName,
      avatarUrl: data.avatarUrl,
      remark: data.remark,
      status: data.status,
      createdAt: data.createdAt,
      pinyin: data.pinyin,
    );
  }

  // ── 不可变更新 ──

  FriendModel copyWith({String? remark, String? status}) {
    return FriendModel(
      uid: uid,
      username: username,
      displayName: displayName,
      avatarUrl: avatarUrl,
      remark: remark ?? this.remark,
      status: status ?? this.status,
      createdAt: createdAt,
      pinyin: pinyin,
    );
  }

  // ── JSON 兼容 ──

  factory FriendModel.fromJson(Map<String, dynamic> json) {
    return FriendModel(
      uid: json['uid'] as int? ?? 0,
      username: json['username'] as String?,
      displayName: json['displayName'] as String?,
      avatarUrl: json['avatarUrl'] as String?,
      remark: json['remark'] as String?,
      status: json['status'] as String? ?? 'active',
      createdAt: json['createdAt'] as int?,
      pinyin: json['pinyin'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
        'uid': uid,
        'username': username,
        'displayName': displayName,
        'avatarUrl': avatarUrl,
        'remark': remark,
        'status': status,
        'createdAt': createdAt,
        'pinyin': pinyin,
      };
}

/// 好友申请 Domain Model。
///
/// 主键 requestId autoIncrement(服务端分配),SENDING 时传 0 让 autoIncrement 接管。
///
/// [status] 使用 proto 定义的 [FriendRequestStatus] 枚举,与 gRPC 接口、本地库
/// 存储的整型值(PENDING=0/ACCEPTED=1/REQUEST_REJECTED=2)完全一致,杜绝字符串
/// 字面量拼写不一致(修复:用户 2 收到申请却显示"待验证"而非"同意/拒绝")。
class FriendRequestModel {
  final int requestId;
  final int fromUid;
  final int toUid; // D-02:接收方 uid,用于 watchPending 查询
  final String? fromUsername;
  final String? fromAvatar;
  final String? message;
  final FriendRequestStatus status; // 请求状态(枚举)
  final int? createdAt;

  const FriendRequestModel({
    required this.requestId,
    required this.fromUid,
    required this.toUid, // 02-09 切换为必填
    this.fromUsername,
    this.fromAvatar,
    this.message,
    this.status = FriendRequestStatus.PENDING,
    this.createdAt,
  });

  String get displayName => fromUsername ?? 'Unknown';

  // ── Drift ↔ Domain ──

  /// Domain → Drift Companion
  ///
  /// requestId = 0 时传 Value.absent() 让 autoIncrement 接管;
  /// createdAt = null 时用当前时间兜底（Drift NOT NULL 约束）;
  /// [status] 以整型枚举值落库,与 SQL DDL 一致。
  FriendRequestsCompanion toCompanion() {
    return FriendRequestsCompanion(
      requestId:
          requestId == 0 ? const Value.absent() : Value(requestId),
      fromUid: Value(fromUid),
      toUid: Value(toUid),
      message: Value(message),
      status: Value(status.value),
      fromUsername: Value(fromUsername),
      fromAvatar: Value(fromAvatar),
      createdAt: Value(createdAt ?? serverClock.nowMs()),
    );
  }

  /// Drift Row → Domain
  ///
  /// 整型枚举值越界(历史脏数据)兜底为 [FriendRequestStatus.PENDING],
  /// 避免 [FriendRequestStatus.valueOf] 返回 null 导致渲染崩溃。
  factory FriendRequestModel.fromDrift(FriendRequest data) {
    return FriendRequestModel(
      requestId: data.requestId,
      fromUid: data.fromUid,
      toUid: data.toUid,
      fromUsername: data.fromUsername,
      fromAvatar: data.fromAvatar,
      message: data.message,
      status: FriendRequestStatus.valueOf(data.status) ??
          FriendRequestStatus.PENDING,
      createdAt: data.createdAt,
    );
  }

  // ── 不可变更新 ──

  FriendRequestModel copyWith({FriendRequestStatus? status}) {
    return FriendRequestModel(
      requestId: requestId,
      fromUid: fromUid,
      toUid: toUid,
      fromUsername: fromUsername,
      fromAvatar: fromAvatar,
      message: message,
      status: status ?? this.status,
      createdAt: createdAt,
    );
  }

  // ── JSON 兼容 ──

  factory FriendRequestModel.fromJson(Map<String, dynamic> json) {
    final raw = json['status'];
    final status = raw is int
        ? FriendRequestStatus.valueOf(raw) ?? FriendRequestStatus.PENDING
        : FriendRequestStatus.PENDING;
    return FriendRequestModel(
      requestId: json['requestId'] as int? ?? 0,
      fromUid: json['fromUid'] as int? ?? 0,
      toUid: json['toUid'] as int? ?? 0,
      fromUsername: json['fromUsername'] as String?,
      fromAvatar: json['fromAvatar'] as String?,
      message: json['message'] as String?,
      status: status,
      createdAt: json['createdAt'] as int?,
    );
  }

  Map<String, dynamic> toJson() => {
        'requestId': requestId,
        'fromUid': fromUid,
        'toUid': toUid,
        'fromUsername': fromUsername,
        'fromAvatar': fromAvatar,
        'message': message,
        'status': status.value,
        'createdAt': createdAt,
      };
}
