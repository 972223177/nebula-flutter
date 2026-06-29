import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../features/chat/providers/connection_provider.dart';
import '../../utils/nebula_logger.dart';
import 'grpc_codec.dart';

/// GrpcCodec 单例 Provider。
final grpcCodecProvider = Provider<GrpcCodec>((ref) {
  final engine = ref.watch(grpcEngineProvider);
  return GrpcCodec(engine);
});

/// 初始化 gRPC 连接。
///
/// 使用 [ProviderContainer] 注入依赖，便于在 runApp 之前/期间调用。
/// host 必须由调用方在调用本函数之前通过 [GrpcEngine.configure] 或
/// [GrpcEngine.initHostByDefault] 完成配置；本函数不再做 host 默认初始化。
///
/// 返回 `true` 表示连接成功，`false` 表示连接失败。
Future<bool> initializeGrpcConnection(ProviderContainer container) async {
  final log = NebulaLogger('GrpcInit');
  try {
    final engine = container.read(grpcEngineProvider);
    // waitConnected=true 阻塞直到 HTTP/2 ready + PONG 完成，
    // 确保后续 checkAuth() 发 tokenReconnect 时连接已就绪
    await engine.connect(waitConnected: true);
    log.info('gRPC 连接初始化完成');
    return true;
  } catch (e) {
    log.error('gRPC 连接初始化失败: $e', error: e);
    return false;
  }
}
