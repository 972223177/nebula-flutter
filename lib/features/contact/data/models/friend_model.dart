/// 好友 Domain Model。
class FriendModel {
  final int uid;
  final String? username;
  final String? displayName;
  final String? avatarUrl;
  final String? remark;
  final String status; // 好友状态
  final int? createdAt;

  const FriendModel({
    required this.uid,
    this.username,
    this.displayName,
    this.avatarUrl,
    this.remark,
    this.status = 'active',
    this.createdAt,
  });

  /// 显示名：displayName > username > 'Unknown'。
  String get display => displayName ?? username ?? 'Unknown';

  factory FriendModel.fromJson(Map<String, dynamic> json) {
    return FriendModel(
      uid: json['uid'] as int? ?? 0,
      username: json['username'] as String?,
      displayName: json['displayName'] as String?,
      avatarUrl: json['avatarUrl'] as String?,
      remark: json['remark'] as String?,
      status: json['status'] as String? ?? 'active',
      createdAt: json['createdAt'] as int?,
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
      };

  FriendModel copyWith({String? remark, String? status}) {
    return FriendModel(
      uid: uid,
      username: username,
      displayName: displayName,
      avatarUrl: avatarUrl,
      remark: remark ?? this.remark,
      status: status ?? this.status,
      createdAt: createdAt,
    );
  }
}

/// 好友请求 Domain Model。
class FriendRequestModel {
  final int requestId;
  final int fromUid;
  final int toUid; // D-02:接收方 uid,用于 watchPending 查询
  final String? fromUsername;
  final String? fromAvatar;
  final String? message;
  final String status; // 请求状态
  final int? createdAt;

  const FriendRequestModel({
    required this.requestId,
    required this.fromUid,
    this.toUid = 0, // 02-09 切换为必填
    this.fromUsername,
    this.fromAvatar,
    this.message,
    this.status = 'pending',
    this.createdAt,
  });

  String get displayName => fromUsername ?? 'Unknown';

  factory FriendRequestModel.fromJson(Map<String, dynamic> json) {
    return FriendRequestModel(
      requestId: json['requestId'] as int? ?? 0,
      fromUid: json['fromUid'] as int? ?? 0,
      toUid: json['toUid'] as int? ?? 0,
      fromUsername: json['fromUsername'] as String?,
      fromAvatar: json['fromAvatar'] as String?,
      message: json['message'] as String?,
      status: json['status'] as String? ?? 'pending',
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
        'status': status,
        'createdAt': createdAt,
      };

  FriendRequestModel copyWith({String? status}) {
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
}
