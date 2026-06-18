import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../../features/chat/providers/connection_provider.dart';
import 'grpc_codec.dart';

/// GrpcCodec 单例 Provider。
final grpcCodecProvider = Provider<GrpcCodec>((ref) {
  final engine = ref.watch(grpcEngineProvider);
  return GrpcCodec(engine);
});

/// 初始化 gRPC 连接。
Future<void> initializeGrpcConnection(WidgetRef ref) async {
  final log = Logger('GrpcInit');
  try {
    final engine = ref.read(grpcEngineProvider);
    await engine.connect();
    log.info('gRPC 连接初始化完成');
  } catch (e) {
    log.severe('gRPC 连接初始化失败: $e');
  }
}
