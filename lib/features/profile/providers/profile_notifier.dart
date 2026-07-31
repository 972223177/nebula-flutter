import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/constants/auth_status.dart';
import 'package:nebula_flutter/core/services/local/database_provider.dart';
import 'package:nebula_flutter/core/utils/nebula_logger.dart';
import 'package:nebula_flutter/features/auth/providers/auth_provider.dart';
import 'package:nebula_flutter/features/profile/data/models/user_info_model.dart';

/// 个人中心页状态。
sealed class ProfileState {
  const ProfileState();
}

/// 加载中。
class ProfileLoading extends ProfileState {
  const ProfileLoading();
}

/// 已加载用户信息（可空：尚未拉取服务端数据时 name/avatar 为空）。
class ProfileLoaded extends ProfileState {
  final UserInfoModel? info;

  const ProfileLoaded({this.info});

  String get displayName => info?.display ?? '未设置';
  String? get avatarUrl => info?.avatarUrl;
}

/// 加载失败（DAO 读取异常）。
class ProfileError extends ProfileState {
  final String message;
  const ProfileError(this.message);
}

/// 当前用户信息的 Notifier。
///
/// 从 [UserInfoDao] 订阅当前登录用户的信息，自动跟随服务端推送更新。
class ProfileNotifier extends Notifier<ProfileState> {
  static final _log = const NebulaLogger('ProfileNotifier');
  StreamSubscription<UserInfoModel?>? _sub;

  @override
  ProfileState build() {
    final authStatus = ref.watch(authStatusProvider);
    if (authStatus != AuthStatus.authenticated) {
      return const ProfileLoaded(info: null);
    }

    final uidStr =
        ref.read(tokenManagerProvider).getCurrentUserId()?.toString();
    final uid = int.tryParse(uidStr ?? '');
    if (uid == null || uid <= 0) return const ProfileLoaded(info: null);

    _sub?.cancel();
    final dao = ref.read(userInfoDaoProvider);
    _sub = dao.watchByUid(uid).listen(
      (info) {
        state = ProfileLoaded(info: info);
      },
      onError: (e) {
        _log.error('监听用户信息失败: $e', error: e);
        state = const ProfileError('加载失败，请稍后重试');
      },
    );

    ref.onDispose(() => _sub?.cancel());

    return const ProfileLoading();
  }
}

/// 当前用户信息的 Provider。
final profileNotifierProvider =
    NotifierProvider<ProfileNotifier, ProfileState>(ProfileNotifier.new);
