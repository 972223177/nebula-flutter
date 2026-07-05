import 'package:nebula_flutter/core/constants/api_methods.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec.dart';
import 'package:nebula_flutter/generated/nebula/user/user.pb.dart';

/// 设置仓库。
///
/// 通过 GrpcCodec 与后端通信处理用户隐私配置。
class SettingsRepository {
  SettingsRepository({required this._codec});

  final GrpcCodec _codec;

  /// 获取隐私配置。
  Future<GetPrivacyResp> getPrivacy() async {
    return _codec.sendRequest<GetPrivacyReq, GetPrivacyResp>(
      method: ApiMethods.userGetPrivacy,
      request: GetPrivacyReq(),
      fromBuffer: GetPrivacyResp.fromBuffer,
    );
  }

  /// 设置隐私配置（当前仅更新 friendApproval 字段）。
  ///
  /// 服务端返回空响应，用 [GrpcCodec.send] 仅校验 code=200 不反序列化。
  Future<void> setPrivacy({required FriendApprovalMode mode}) async {
    await _codec.send(
      method: ApiMethods.userSetPrivacy,
      request: SetPrivacyReq(friendApproval: mode),
    );
  }
}
