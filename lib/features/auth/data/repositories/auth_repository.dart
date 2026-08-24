import 'package:fixnum/fixnum.dart' show Int64;
import 'package:nebula_flutter/core/constants/api_methods.dart';
import 'package:nebula_flutter/core/error/app_exceptions.dart';
import 'package:nebula_flutter/core/services/auth/token_manager.dart';
import 'package:nebula_flutter/core/services/grpc/cancel_token.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec.dart';
import 'package:nebula_flutter/core/services/local/daos/user_info_dao.dart';
import 'package:nebula_flutter/core/services/server_clock.dart';
import 'package:nebula_flutter/core/utils/device_manager.dart';
import 'package:nebula_flutter/core/models/user_info_model.dart';
import 'package:nebula_flutter/generated/nebula/user/user.pb.dart';

/// 认证仓库。
///
/// 通过 GrpcCodec 与后端通信处理登录/注册流程，
/// 成功后同步写入 [UserInfoDao] 供 Profile 页面读取。
class AuthRepository {
  AuthRepository({
    required this._codec,
    required this._tokenManager,
    required this._deviceManager,
    required this._userInfoDao,
    this.onToolsVersionHash,
    this.onSkillsVersionHash,
  });

  final GrpcCodec _codec;
  final TokenManager _tokenManager;
  final DeviceManager _deviceManager;
  final UserInfoDao _userInfoDao;

  /// 登录/注册/token 重连成功后，服务端下发的外部服务工具清单版本哈希
  /// （`tools_version_hash`）回调。
  ///
  /// 组合根注入真实回调写入 [ToolsVersionHashStore]，供 [NebulaServiceRegistry]
  /// 驱动工具列表缓存刷新（推理前不再每次调用 tools/list）。可选：未注入时
  /// 登录流程不记录 hash（缓存退化为 TTL 判定，不影响既有调用方 / 测试 Fake）。
  final void Function(String? toolsVersionHash)? onToolsVersionHash;

  /// 登录/注册/token 重连成功后，服务端下发的 Skill Manifest 清单版本哈希
  /// （`skills_version_hash`）回调。
  ///
  /// 组合根注入真实回调写入 [SkillManifestVersionHashStore]，供
  /// [ManifestSkillRegistry] 驱动 skill 缓存刷新（与 tools_version_hash 同模式）。
  /// 可选：未注入时登录流程不记录 hash（不影响既有调用方 / 测试 Fake）。
  final void Function(String? skillsVersionHash)? onSkillsVersionHash;

  /// 密码登录
  Future<String> login(
    String username,
    String password, {
    CancelToken? cancelToken,
  }) async {
    final request = LoginReq(
      username: username,
      password: password,
      deviceType: _deviceManager.getDeviceType(),
      deviceId: _deviceManager.getDeviceId(),
    );

    final sentAt = DateTime.now().millisecondsSinceEpoch;
    final response = await _codec.sendRequest<LoginReq, LoginResp>(
      method: ApiMethods.userLogin,
      request: request,
      fromBuffer: LoginResp.fromBuffer,
      requiresAuth: false,
      cancelToken: cancelToken,
    );
    final receivedAt = DateTime.now().millisecondsSinceEpoch;

    // 同步服务端时间(关键:用 serverNow 校准客户端时钟,见 ServerClock 注释)
    if (response.hasServerNow()) {
      serverClock.recordServerNow(
        response.serverNow.toInt(),
        sentAtClientMs: sentAt,
        receivedAtClientMs: receivedAt,
      );
    }

    final token = response.token;
    // 防御：GrpcCodec 已保证 code=200 才到这里，但不信任空 token（A2）。
    if (token.isEmpty) {
      throw const ServerException('登录失败：服务端未返回有效 token', code: -1);
    }
    await _tokenManager.saveToken(token);
    // 记录服务端下发的工具清单版本哈希（供工具列表缓存刷新）。
    onToolsVersionHash?.call(
      response.hasToolsVersionHash() ? response.toolsVersionHash : null,
    );
    // 记录服务端下发的 Skill Manifest 版本哈希（供 skill 缓存刷新）。
    onSkillsVersionHash?.call(
      response.hasSkillsVersionHash() ? response.skillsVersionHash : null,
    );
    final userId = response.userId.toInt();
    if (userId > 0) {
      await _tokenManager.saveUserId(userId);
      await _userInfoDao.upsert(
        UserInfoModel(
          uid: userId,
          username: username,
          updatedAt: serverClock.nowMs(),
        ),
      );
    }
    // 从服务端同步完整用户资料（avatarUrl 等字段）
    await _syncProfile(token, userId);
    return token;
  }

  /// Token 重连
  Future<String> tokenReconnect(
    String token, {
    CancelToken? cancelToken,
  }) async {
    final request = LoginReq(
      token: token,
      deviceType: _deviceManager.getDeviceType(),
      deviceId: _deviceManager.getDeviceId(),
    );

    final sentAt = DateTime.now().millisecondsSinceEpoch;
    final response = await _codec.sendRequest<LoginReq, LoginResp>(
      method: ApiMethods.userLogin,
      request: request,
      fromBuffer: LoginResp.fromBuffer,
      metadata: {ApiMethods.authorizationHeader: token},
      cancelToken: cancelToken,
    );
    final receivedAt = DateTime.now().millisecondsSinceEpoch;

    // 每次重连/重认证都刷新 offset(长时间运行时钟漂移的兜底)
    if (response.hasServerNow()) {
      serverClock.recordServerNow(
        response.serverNow.toInt(),
        sentAtClientMs: sentAt,
        receivedAtClientMs: receivedAt,
      );
    }

    final newToken = response.token;
    if (newToken.isNotEmpty) {
      await _tokenManager.saveToken(newToken);
    }
    // token 重连同样下发最新工具清单版本哈希（服务端发版后重连即刷新）。
    onToolsVersionHash?.call(
      response.hasToolsVersionHash() ? response.toolsVersionHash : null,
    );
    // token 重连同样下发最新 Skill Manifest 版本哈希（服务端发版后重连即刷新）。
    onSkillsVersionHash?.call(
      response.hasSkillsVersionHash() ? response.skillsVersionHash : null,
    );
    final userId = response.userId.toInt();
    if (userId > 0) {
      await _tokenManager.saveUserId(userId);
    }
    return newToken;
  }

  /// 注册
  Future<String> register({
    required String username,
    required String password,
    required String nickname,
    CancelToken? cancelToken,
  }) async {
    final request = RegisterReq(
      username: username,
      password: password,
      nickname: nickname,
      deviceType: _deviceManager.getDeviceType(),
      deviceId: _deviceManager.getDeviceId(),
    );

    final response = await _codec.sendRequest<RegisterReq, RegisterResp>(
      method: ApiMethods.userRegister,
      request: request,
      fromBuffer: RegisterResp.fromBuffer,
      requiresAuth: false,
      cancelToken: cancelToken,
    );

    final token = response.token;
    if (token.isEmpty) {
      throw const ServerException('注册失败：服务端未返回有效 token', code: -1);
    }
    await _tokenManager.saveToken(token);
    // 注册即登录，同样记录工具清单版本哈希。
    onToolsVersionHash?.call(
      response.hasToolsVersionHash() ? response.toolsVersionHash : null,
    );
    // 注册即登录，同样记录 Skill Manifest 版本哈希。
    onSkillsVersionHash?.call(
      response.hasSkillsVersionHash() ? response.skillsVersionHash : null,
    );
    final uid = response.uid.toInt();
    if (uid > 0) {
      await _tokenManager.saveUserId(uid);
      await _userInfoDao.upsert(
        UserInfoModel(
          uid: uid,
          username: username,
          displayName: nickname,
          updatedAt: serverClock.nowMs(),
        ),
      );
    }
    // 会话建立后同步完整用户资料
    await _syncProfile(token, uid);
    return token;
  }

  /// 从服务端拉取完整用户资料并写入本地 DB。
  Future<void> _syncProfile(String token, int userId) async {
    try {
      final profile = await _codec.sendRequest<GetProfileReq, GetProfileResp>(
        method: ApiMethods.userGetProfile,
        request: GetProfileReq(uid: Int64(userId)),
        fromBuffer: GetProfileResp.fromBuffer,
        metadata: {ApiMethods.authorizationHeader: token},
      );
      if (profile.uid.toInt() > 0) {
        await _userInfoDao.upsert(
          UserInfoModel(
            uid: profile.uid.toInt(),
            username: profile.username,
            displayName: profile.hasDisplayName() ? profile.displayName : null,
            avatarUrl: profile.hasAvatarUrl() ? profile.avatarUrl : null,
            updatedAt: serverClock.nowMs(),
          ),
        );
      }
    } catch (_) {
      // 同步失败不阻塞流程
    }
  }

  /// 通知服务端用户主动登出（D-07）。
  ///
  /// 服务端收到后注销当前 Session（L1+L2+设备类型映射全清）并关闭连接。
  /// 不推送 LOGOUT(DISCONNECT) 事件（D-08a: 服务端已改，无竞态）。
  ///
  /// 调用方应在收到 200 后执行 [TokenService.revoke] 切流。
  Future<void> logout({
    CancelToken? cancelToken,
  }) async {
    // user/logout 响应无 result 字段，sendRequest 在 resultBytes=null 时
    // 返回 fromBuffer([]) 默认实例。LogoutReq 是空消息，可复用为 response type。
    await _codec.sendRequest<LogoutReq, LogoutReq>(
      method: ApiMethods.userLogout,
      request: LogoutReq(),
      fromBuffer: LogoutReq.fromBuffer,
      cancelToken: cancelToken,
    );
  }
}
