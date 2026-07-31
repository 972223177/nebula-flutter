import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nebula_flutter/core/services/grpc/grpc_codec_provider.dart';
import 'package:nebula_flutter/features/chat/data/repositories/message_repository.dart';

/// [MessageRepository] 单例 Provider。
///
/// 注入 [grpcCodecProvider]，由 gRPC 引擎统一管理连接生命周期。
final messageRepositoryProvider = Provider<MessageRepository>((ref) {
  final codec = ref.watch(grpcCodecProvider);
  return MessageRepository(codec: codec);
});
