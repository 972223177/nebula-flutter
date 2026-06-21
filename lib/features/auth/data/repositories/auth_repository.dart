import 'package:nebula_flutter/core/constants/api_methods.dart';
import 'package:nebula_flutter/core/services/auth/token_manager.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec.dart';
import 'package:nebula_flutter/core/utils/device_manager.dart';
import 'package:nebula_flutter/generated/nebula/user/user.pb.dart';

/// 认证仓库。
///
/// 通过 GrpcCodec 与后端通信处理登录/注册流程。
class AuthRepository {
  AuthRepository({
    required this._codec,
    required this._tokenManager,
    required this._deviceManager,
  });

  final GrpcCodec _codec;
  final TokenManager _tokenManager;
  final DeviceManager _deviceManager;

  /// 密码登录
  Future<String> login(String username, String password) async {
    final request = LoginReq(
      username: username,
      password: password,
      deviceType: _deviceManager.getDeviceType(),
      deviceId: _deviceManager.getDeviceId(),
    );

    final response = await _codec.sendRequest<LoginReq, LoginResp>(
      method: ApiMethods.userLogin,
      request: request,
      fromBuffer: LoginResp.fromBuffer,
    );

    final token = response.token;
    await _tokenManager.saveToken(token);
    final userId = response.userId.toInt();
    if (userId > 0) {
      await _tokenManager.saveUserId(userId);
    }
    return token;
  }

  /// Token 重连
  Future<String> tokenReconnect(String token) async {
    final request = LoginReq(
      token: token,
      deviceType: _deviceManager.getDeviceType(),
      deviceId: _deviceManager.getDeviceId(),
    );

    final response = await _codec.sendRequest<LoginReq, LoginResp>(
      method: ApiMethods.userLogin,
      request: request,
      fromBuffer: LoginResp.fromBuffer,
      metadata: {ApiMethods.authorizationHeader: token},
    );

    final newToken = response.token;
    if (newToken.isNotEmpty) {
      await _tokenManager.saveToken(newToken);
    }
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
  }) async {
    final request = RegisterReq(
      username: username,
      password: password,
      nickname: nickname,
    );

    final response = await _codec.sendRequest<RegisterReq, RegisterResp>(
      method: ApiMethods.userRegister,
      request: request,
      fromBuffer: RegisterResp.fromBuffer,
    );

    final token = response.token;
    await _tokenManager.saveToken(token);
    final uid = response.uid.toInt();
    if (uid > 0) {
      await _tokenManager.saveUserId(uid);
    }
    return token;
  }
}
