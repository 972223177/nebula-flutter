/// 用户信息 Domain Model（Phase 6）。
class UserInfoModel {
  final int uid;
  final String username;
  final String? displayName;
  final String? avatarUrl;
  final int updatedAt;

  const UserInfoModel({
    required this.uid,
    required this.username,
    this.displayName,
    this.avatarUrl,
    required this.updatedAt,
  });

  String get display => displayName ?? username;

  UserInfoModel copyWith({
    String? displayName,
    String? avatarUrl,
    int? updatedAt,
  }) {
    return UserInfoModel(
      uid: uid,
      username: username,
      displayName: displayName ?? this.displayName,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}
