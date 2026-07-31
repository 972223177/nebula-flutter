import 'package:nebula_flutter/core/constants/api_methods.dart';
import 'package:nebula_flutter/core/error/error_mapper.dart';

import 'package:nebula_flutter/core/services/grpc/cancel_token.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_caller.dart';
import 'package:nebula_flutter/core/services/grpc/buffered_request.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_response.dart';

/// 授权失效统一拦截器（interceptor）。
///
/// 位于 [GrpcCodec]（编解码）与 [GrpcCaller]（传输）之间：所有经 codec 出口的
/// 业务请求最终都通过 [sendOrRetry] 发送。当响应属于「授权失效」系列码
/// (1001/1101/1102/1103) 时，先触发 [refresh]（= `TokenService.handleTokenInvalid`，
/// 内部自动刷新，刷新失败才登出），再用刷新后的新 token **自动重试一次**原请求，
/// 重试仍失败则直接透传响应，由上层 codec 映射为异常（业界标准：无感续期）。
///
/// 设计目的：
/// - 避免每个 Repository/Notifier 各自 catch [UnauthorizedException] 触发的散弹式改动；
/// - 把认证编排从「纯编解码」的 [GrpcCodec] 中剥离，保持各文件职责单一。
class GrpcUnauthorizedHandler {
  final GrpcCaller caller;

  /// 授权失效回调，由 [grpcCodecProvider] 注入（= `TokenService.handleTokenInvalid`）。
  final Future<void> Function() refresh;

  /// 读取「当前最新 token」的回调，由 [grpcCodecProvider] 注入（= `TokenManager.getToken`）。
  ///
  /// token 权威来源（持久化源头）；[GrpcCodec] 主路径与重试路径均复用本回调，
  /// 不依赖 [GrpcCaller]/[GrpcConnection] 内部镜像。刷新链路
  /// [AuthRepository.tokenReconnect] 会把新 token 写回 [TokenManager]，
  /// 故刷新后此处读到的是权威最新值。
  final String? Function() getToken;

  GrpcUnauthorizedHandler(
    this.caller, {
    required this.refresh,
    required this.getToken,
  });

  /// 发送请求；遇授权失效则刷新 token 并重试一次。
  Future<GrpcResponse> sendOrRetry({
    required String method,
    required List<int> requestBytes,
    required Map<String, String> metadata,
    required bool requiresAuth,
    CancelToken? cancelToken,
    RequestPriority priority = RequestPriority.normal,
  }) async {
    var response = await caller.send(
      method,
      requestBytes,
      metadata: metadata,
      cancelToken: cancelToken,
      priority: priority,
    );
    if (_isUnauthorizedCode(response.code)) {
      await refresh();
      // 用刷新后的最新 token 重建 metadata 并重试（requiresAuth 才注入）。
      // token 取自持久化源头，而非 caller 镜像。
      final retryMetadata = <String, String>{...metadata};
      if (requiresAuth) {
        retryMetadata[ApiMethods.authorizationHeader] = getToken() ?? '';
      }
      response = await caller.send(
        method,
        requestBytes,
        metadata: retryMetadata,
        cancelToken: cancelToken,
      );
    }
    return response;
  }

  /// 是否属于「授权失效」系列码（映射为 `UnauthorizedException`）。
  static bool _isUnauthorizedCode(int code) =>
      code == ErrorMapper.unauthorized ||
      code == ErrorMapper.tokenInvalid ||
      code == ErrorMapper.tokenExpired ||
      code == ErrorMapper.loginDeviceMismatch;
}
