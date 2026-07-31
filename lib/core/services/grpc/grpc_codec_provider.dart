import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/features/auth/providers/auth_provider.dart';
import 'package:nebula_flutter/features/auth/providers/token_service.dart';
import 'package:nebula_flutter/core/services/grpc/connection_provider.dart';
import 'package:nebula_flutter/core/utils/nebula_logger.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_codec.dart';
import 'package:nebula_flutter/core/services/grpc/grpc_unauthorized_handler.dart';

/// GrpcCodec 单例 Provider。
///
/// 注入 [GrpcUnauthorizedHandler]：所有业务请求遇到 1001/110x 时由拦截器统一触发
/// [TokenService.handleTokenInvalid]（自动刷新 → 失败才登出）并重试一次，调用方零改动。
/// 认证编排集中在拦截器内，[GrpcCodec] 保持纯编解码职责。
final grpcCodecProvider = Provider<GrpcCodec>((ref) {
  final caller = ref.watch(grpcCallerProvider);
  // token 读取源已由 [grpcCallerProvider] 在构造 caller 时提前注入（早于 connect），
  // 此处无需再 setTokenSource。caller 在所有使用点实时拉取，与持久化层天然一致。
  return GrpcCodec(
    caller,
    unauthorizedHandler: GrpcUnauthorizedHandler(
      caller,
      refresh: () =>
          ref.read(tokenServiceProvider.notifier).handleTokenInvalid(),
      getToken: () => ref.read(tokenManagerProvider).getToken(),
    ),
  );
});

/// 初始化 gRPC 连接。
///
/// 使用 [ProviderContainer] 注入依赖，便于在 runApp 之前/期间调用。
/// host 必须由调用方在调用本函数之前通过 [GrpcConnection.configure] 或
/// [GrpcConnection.initHostByDefault] 完成配置；本函数不再做 host 默认初始化。
///
/// 返回 `true` 表示连接成功，`false` 表示连接失败。
Future<bool> initializeGrpcConnection(ProviderContainer container) async {
  final log = const NebulaLogger('GrpcInit');
  try {
    final connection = container.read(grpcConnectionProvider);
    // waitConnected=true 阻塞直到 HTTP/2 ready + PONG 完成，
    // 确保后续 checkAuth() 发 tokenReconnect 时连接已就绪
    await connection.connect(waitConnected: true);
    log.info('gRPC 连接初始化完成');
    return true;
  } catch (e) {
    log.error('gRPC 连接初始化失败: $e', error: e);
    return false;
  }
}
